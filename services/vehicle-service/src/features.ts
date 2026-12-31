/**
 * Feature flags. A flag is on only when the environment variable FEATURE_<NAME> is exactly "true"; the Helm
 * values (features: { attachments: true }) set them per environment. Anything unset is off.
 * The name is upper-cased and "-" becomes "_", so isEnabled('service-photos') reads FEATURE_SERVICE_PHOTOS.
 * Flags are read at call time, but they only change when the pod restarts, i.e. on a deploy.
 * See CONTRIBUTING.md (Feature flags): every flag needs an owner and a removal date.
 */
export function isEnabled(name: string): boolean {
  const key = `FEATURE_${name.toUpperCase().replace(/-/g, '_')}`;
  return process.env[key] === 'true';
}
