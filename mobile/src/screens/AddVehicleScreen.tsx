import React, { useState } from 'react';
import { ActivityIndicator, Button, ScrollView, StyleSheet, Text, TextInput, TouchableOpacity, View } from 'react-native';
import { createVehicle } from '../services/vehicleApi';
import { errorMessage } from '../utils/errorMessage';

export default function AddVehicleScreen({ navigation }: any) {
  const [nickname, setNickname] = useState('');
  const [make, setMake] = useState('');
  const [model, setModel] = useState('');
  const [year, setYear] = useState('');
  const [mileage, setMileage] = useState('');
  const [unit, setUnit] = useState<'km' | 'mi'>('km');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const handleSave = async () => {
    const yearNumber = Number(year);
    if (!make.trim() || !model.trim()) {
      setError('Make and model are required');
      return;
    }
    if (!Number.isInteger(yearNumber) || yearNumber < 1900 || yearNumber > 2100) {
      setError('Enter a year between 1900 and 2100');
      return;
    }
    const mileageNumber = mileage.trim() === '' ? undefined : Number(mileage);
    if (mileageNumber !== undefined && (!Number.isInteger(mileageNumber) || mileageNumber < 0)) {
      setError('Mileage must be a whole number, 0 or more');
      return;
    }
    setError(null);
    setBusy(true);
    try {
      await createVehicle({
        nickname: nickname.trim() || undefined,
        make: make.trim(),
        model: model.trim(),
        year: yearNumber,
        currentMileage: mileageNumber,
        mileageUnit: unit,
      });
      navigation.goBack();
    } catch (err) {
      setError(errorMessage(err, 'Could not save the vehicle. Please try again.'));
      setBusy(false);
    }
  };

  return (
    <ScrollView contentContainerStyle={styles.container} keyboardShouldPersistTaps="handled">
      <TextInput style={styles.input} placeholder="Nickname (optional)" value={nickname} onChangeText={setNickname} />
      <TextInput style={styles.input} placeholder="Make" value={make} onChangeText={setMake} />
      <TextInput style={styles.input} placeholder="Model" value={model} onChangeText={setModel} />
      <TextInput style={styles.input} placeholder="Year" keyboardType="number-pad" value={year} onChangeText={setYear} />
      <TextInput
        style={styles.input}
        placeholder="Current mileage (optional)"
        keyboardType="number-pad"
        value={mileage}
        onChangeText={setMileage}
      />
      <View style={styles.units}>
        {(['km', 'mi'] as const).map((u) => (
          <TouchableOpacity key={u} style={[styles.unit, unit === u && styles.unitOn]} onPress={() => setUnit(u)}>
            <Text style={unit === u ? styles.unitTextOn : undefined}>{u}</Text>
          </TouchableOpacity>
        ))}
      </View>
      {error ? <Text style={styles.error}>{error}</Text> : null}
      {busy ? <ActivityIndicator /> : <Button title="Save vehicle" onPress={handleSave} />}
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  container: { padding: 24 },
  input: { borderWidth: 1, borderColor: '#ccc', borderRadius: 8, padding: 12, marginBottom: 16 },
  units: { flexDirection: 'row', marginBottom: 16 },
  unit: { borderWidth: 1, borderColor: '#ccc', borderRadius: 8, paddingVertical: 8, paddingHorizontal: 20, marginRight: 8 },
  unitOn: { backgroundColor: '#2563eb', borderColor: '#2563eb' },
  unitTextOn: { color: '#fff' },
  error: { color: 'red', marginBottom: 16 },
});
