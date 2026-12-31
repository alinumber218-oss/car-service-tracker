import { VehicleOwnershipResponse } from '@car-tracker/shared-types';
import { Router } from 'express';
import { z } from 'zod';
import { vehiclePool } from '../db/pool';
import { asyncHandler } from '../middleware/asyncHandler';
import { AuthedRequest, verifyAccessToken } from '../middleware/verifyToken';
import { isPlausibleMileageUpdate } from '../utils/mileage';
import { MAX_MILEAGE, parseUuid } from '../utils/validation';

const router = Router();
router.use(verifyAccessToken);

const createVehicleSchema = z.object({
  nickname: z.string().max(100).optional(),
  make: z.string().min(1).max(50),
  model: z.string().min(1).max(50),
  year: z.number().int().min(1900).max(2100),
  vin: z.string().max(17).optional(),
  licensePlate: z.string().max(20).optional(),
  color: z.string().max(30).optional(),
  currentMileage: z.number().int().min(0).max(MAX_MILEAGE).optional(),
  mileageUnit: z.enum(['km', 'mi']).optional(),
});

const updateMileageSchema = z.object({
  mileage: z.number().int().min(0).max(MAX_MILEAGE),
  source: z.enum(['manual', 'service_log', 'obd2']).optional(),
});

function toVehicle(row: any) {
  return {
    id: row.id,
    userId: row.user_id,
    nickname: row.nickname,
    make: row.make,
    model: row.model,
    year: row.year,
    vin: row.vin,
    licensePlate: row.license_plate,
    color: row.color,
    photoUrl: row.photo_url,
    currentMileage: row.current_mileage,
    mileageUnit: row.mileage_unit,
    isArchived: row.is_archived,
    createdAt: row.created_at,
    updatedAt: row.updated_at,
  };
}

// GET /vehicles - list the authenticated user's vehicles
router.get(
  '/',
  asyncHandler<AuthedRequest>(async (req, res) => {
    const result = await vehiclePool.query(
      `SELECT * FROM vehicles WHERE user_id = $1 AND is_archived = FALSE ORDER BY created_at DESC`,
      [req.userId],
    );
    res.json({ vehicles: result.rows.map(toVehicle) });
  }),
);

// POST /vehicles - create a vehicle
router.post(
  '/',
  asyncHandler<AuthedRequest>(async (req, res) => {
    const parsed = createVehicleSchema.safeParse(req.body);
    if (!parsed.success) return res.status(400).json({ error: parsed.error.flatten() });

    const v = parsed.data;
    const result = await vehiclePool.query(
      `INSERT INTO vehicles
         (user_id, nickname, make, model, year, vin, license_plate, color, current_mileage, mileage_unit)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)
       RETURNING *`,
      [
        req.userId,
        v.nickname ?? null,
        v.make,
        v.model,
        v.year,
        v.vin ?? null,
        v.licensePlate ?? null,
        v.color ?? null,
        v.currentMileage ?? 0,
        v.mileageUnit ?? 'km',
      ],
    );

    return res.status(201).json({ vehicle: toVehicle(result.rows[0]) });
  }),
);

// GET /vehicles/:id
router.get(
  '/:id',
  asyncHandler<AuthedRequest>(async (req, res) => {
    const id = parseUuid(req.params.id);
    if (!id) return res.status(404).json({ error: 'Vehicle not found' });

    const result = await vehiclePool.query(
      `SELECT * FROM vehicles WHERE id = $1 AND user_id = $2`,
      [id, req.userId],
    );
    if (result.rows.length === 0) return res.status(404).json({ error: 'Vehicle not found' });
    return res.json({ vehicle: toVehicle(result.rows[0]) });
  }),
);

// GET /vehicles/:id/ownership - does this vehicle belong to the token's user?
// Called by service-log-service with the user's own token (the contract is in
// libs/shared-types/src/ownership.ts). The answer for "not yours" and "does not exist" is the same.
router.get(
  '/:id/ownership',
  asyncHandler<AuthedRequest>(async (req, res) => {
    const id = parseUuid(req.params.id);
    if (!id) return res.status(404).json({ error: 'Vehicle not found' });

    const result = await vehiclePool.query(
      `SELECT 1 FROM vehicles WHERE id = $1 AND user_id = $2`,
      [id, req.userId],
    );
    if (result.rows.length === 0) return res.status(404).json({ error: 'Vehicle not found' });
    const body: VehicleOwnershipResponse = { owned: true };
    return res.json(body);
  }),
);

// POST /vehicles/:id/mileage - log a new mileage reading
router.post(
  '/:id/mileage',
  asyncHandler<AuthedRequest>(async (req, res) => {
    const id = parseUuid(req.params.id);
    if (!id) return res.status(404).json({ error: 'Vehicle not found' });

    const parsed = updateMileageSchema.safeParse(req.body);
    if (!parsed.success) return res.status(400).json({ error: parsed.error.flatten() });
    const { mileage, source } = parsed.data;

    // One transaction, with the vehicle row locked, so two simultaneous
    // readings cannot both pass the "not lower than current" check.
    const client = await vehiclePool.connect();
    try {
      await client.query('BEGIN');

      const vehicle = await client.query(
        `SELECT current_mileage FROM vehicles WHERE id = $1 AND user_id = $2 FOR UPDATE`,
        [id, req.userId],
      );
      if (vehicle.rows.length === 0) {
        await client.query('ROLLBACK');
        return res.status(404).json({ error: 'Vehicle not found' });
      }

      const current: number = vehicle.rows[0].current_mileage;
      if (!isPlausibleMileageUpdate(current, mileage)) {
        await client.query('ROLLBACK');
        return res.status(409).json({
          error: 'Mileage cannot be lower than the current reading',
          currentMileage: current,
        });
      }

      await client.query(
        `UPDATE vehicles SET current_mileage = $1, updated_at = now() WHERE id = $2`,
        [mileage, id],
      );
      const result = await client.query(
        `INSERT INTO mileage_history (vehicle_id, mileage, source)
         VALUES ($1, $2, $3) RETURNING *`,
        [id, mileage, source ?? 'manual'],
      );
      await client.query('COMMIT');

      return res.status(201).json({
        mileageEntry: {
          id: result.rows[0].id,
          vehicleId: result.rows[0].vehicle_id,
          mileage: result.rows[0].mileage,
          recordedAt: result.rows[0].recorded_at,
          source: result.rows[0].source,
        },
      });
    } catch (err) {
      await client.query('ROLLBACK').catch(() => undefined);
      throw err;
    } finally {
      client.release();
    }
  }),
);

export default router;
