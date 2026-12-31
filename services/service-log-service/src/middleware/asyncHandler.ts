import { NextFunction, Request, RequestHandler, Response } from 'express';

/**
 * Express 4 does not catch errors from async route handlers: a rejected
 * promise (for example a database error) becomes an unhandled rejection and
 * crashes the whole process. This wrapper forwards the error to Express's
 * error handler instead.
 */
export function asyncHandler<R extends Request = Request>(
  handler: (req: R, res: Response, next: NextFunction) => Promise<unknown>,
): RequestHandler {
  return (req, res, next) => {
    handler(req as R, res, next).catch(next);
  };
}
