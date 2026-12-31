import React, { useCallback, useState } from 'react';
import { useFocusEffect } from '@react-navigation/native';
import { FlatList, StyleSheet, Text, View } from 'react-native';
import { getVehicle, listServiceLogs } from '../services/vehicleApi';
import { errorMessage } from '../utils/errorMessage';

export default function VehicleDetailScreen({ route }: any) {
  const { vehicleId } = route.params;
  const [vehicle, setVehicle] = useState<any>(null);
  const [logs, setLogs] = useState<any[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  useFocusEffect(
    useCallback(() => {
      let active = true;
      setLoading(true);
      setError(null);
      Promise.all([getVehicle(vehicleId), listServiceLogs(vehicleId)])
        .then(([v, l]) => {
          if (!active) {return;}
          setVehicle(v);
          setLogs(l);
        })
        .catch((err) => active && setError(errorMessage(err, 'Could not load this vehicle.')))
        .finally(() => active && setLoading(false));
      return () => {
        active = false;
      };
    }, [vehicleId]),
  );

  return (
    <View style={styles.container}>
      {loading && <Text>Loading...</Text>}
      {error ? <Text style={styles.error}>{error}</Text> : null}
      {vehicle ? (
        <View style={styles.summary}>
          <Text style={styles.title}>{vehicle.nickname || `${vehicle.make} ${vehicle.model}`}</Text>
          <Text style={styles.subtitle}>
            {vehicle.year} {vehicle.make} {vehicle.model}
          </Text>
          <Text style={styles.subtitle}>
            {vehicle.currentMileage} {vehicle.mileageUnit}
          </Text>
        </View>
      ) : null}
      {vehicle ? <Text style={styles.heading}>Service history</Text> : null}
      <FlatList
        data={logs}
        keyExtractor={(item) => item.id}
        ListEmptyComponent={vehicle ? <Text>No services logged yet.</Text> : null}
        renderItem={({ item }) => (
          <View style={styles.card}>
            <Text style={styles.cardTitle}>{item.customTypeName || `Service #${item.serviceTypeId ?? ''}`}</Text>
            <Text style={styles.subtitle}>
              {String(item.serviceDate).slice(0, 10)}
              {item.mileageAtService != null ? ` · ${item.mileageAtService} ${vehicle?.mileageUnit ?? ''}` : ''}
              {item.cost != null ? ` · ${item.cost} ${item.currency ?? ''}` : ''}
            </Text>
            {item.shopName ? <Text style={styles.subtitle}>{item.shopName}</Text> : null}
          </View>
        )}
      />
    </View>
  );
}

const styles = StyleSheet.create({
  container: { flex: 1, padding: 16 },
  error: { color: 'red', marginBottom: 12 },
  summary: { marginBottom: 16 },
  title: { fontSize: 22, fontWeight: '600' },
  subtitle: { color: '#666', marginTop: 4 },
  heading: { fontSize: 18, fontWeight: '600', marginBottom: 12 },
  card: { padding: 16, borderRadius: 8, backgroundColor: '#f2f2f2', marginBottom: 12 },
  cardTitle: { fontSize: 16, fontWeight: '600' },
});
