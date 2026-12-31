/**
 * Phone numbers are stored and compared in E.164 form: "+", a country code that does not start with 0, and at
 * most 15 digits in all. Spaces, dashes, dots and brackets are accepted on input and removed. A number without the
 * leading "+" is refused, because guessing the country would send codes to the wrong person.
 */
const E164 = /^\+[1-9]\d{7,14}$/;

export function normalizePhone(input: unknown): string | null {
  if (typeof input !== 'string') return null;
  const cleaned = input.trim().replace(/[\s\-.()]/g, '');
  return E164.test(cleaned) ? cleaned : null;
}

/** The last four digits, for showing "the number ending 0123" without exposing the rest. */
export function phoneLast4(phone: string): string {
  return phone.slice(-4);
}
