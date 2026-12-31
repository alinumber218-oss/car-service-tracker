import React, { useEffect, useState } from 'react';
import { ActivityIndicator, Button, StyleSheet, View } from 'react-native';
import { NavigationContainer, createNavigationContainerRef } from '@react-navigation/native';
import { createNativeStackNavigator } from '@react-navigation/native-stack';
import AddVehicleScreen from '../screens/AddVehicleScreen';
import LoginScreen from '../screens/LoginScreen';
import RegisterScreen from '../screens/RegisterScreen';
import VehicleDetailScreen from '../screens/VehicleDetailScreen';
import VehicleListScreen from '../screens/VehicleListScreen';
import { setOnAuthLost } from '../services/api';
import { logout, restoreSession } from '../services/authApi';

export type RootStackParamList = {
  Login: undefined;
  Register: undefined;
  VehicleList: undefined;
  VehicleDetail: { vehicleId: string };
  AddVehicle: undefined;
};

const Stack = createNativeStackNavigator<RootStackParamList>();
const navigationRef = createNavigationContainerRef<RootStackParamList>();

function goToLogin() {
  if (navigationRef.isReady()) {
    navigationRef.reset({ index: 0, routes: [{ name: 'Login' }] });
  }
}

async function handleLogout() {
  await logout();
  goToLogin();
}

function renderLogoutButton() {
  return <Button title="Log out" onPress={handleLogout} />;
}

const styles = StyleSheet.create({
  loading: { flex: 1, justifyContent: 'center' },
});

export default function AppNavigator() {
  // null while the stored login is being checked at start-up
  const [initialRoute, setInitialRoute] = useState<'Login' | 'VehicleList' | null>(null);

  useEffect(() => {
    setOnAuthLost(goToLogin);
    let active = true;
    restoreSession()
      .then((ok) => active && setInitialRoute(ok ? 'VehicleList' : 'Login'))
      .catch(() => active && setInitialRoute('Login'));
    return () => {
      active = false;
      setOnAuthLost(null);
    };
  }, []);

  if (initialRoute === null) {
    return (
      <View style={styles.loading}>
        <ActivityIndicator />
      </View>
    );
  }

  return (
    <NavigationContainer ref={navigationRef}>
      <Stack.Navigator initialRouteName={initialRoute}>
        <Stack.Screen name="Login" component={LoginScreen} options={{ headerShown: false }} />
        <Stack.Screen name="Register" component={RegisterScreen} options={{ title: 'Create account' }} />
        <Stack.Screen
          name="VehicleList"
          component={VehicleListScreen}
          options={{
            title: 'My Vehicles',
            headerBackVisible: false,
            headerRight: renderLogoutButton,
          }}
        />
        <Stack.Screen name="VehicleDetail" component={VehicleDetailScreen} options={{ title: 'Vehicle' }} />
        <Stack.Screen name="AddVehicle" component={AddVehicleScreen} options={{ title: 'Add vehicle' }} />
      </Stack.Navigator>
    </NavigationContainer>
  );
}
