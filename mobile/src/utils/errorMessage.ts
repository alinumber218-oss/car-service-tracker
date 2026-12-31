/**
 * Turns anything a failed request can throw into plain text that is safe to put in a <Text>.
 *
 * The services answer errors as { error: "text" } or, for invalid input, { error: { formErrors, fieldErrors } }
 * (zod's flatten()). Rendering that object directly crashes React Native ("Objects are not valid as a React
 * child"), so every screen shows errorMessage(err) and never err.response.data.error itself.
 */
const MAX_LENGTH = 300;

const clamp = (text: string) => (text.length > MAX_LENGTH ? `${text.slice(0, MAX_LENGTH - 1)}…` : text);

function fromValidation(error: any): string | null {
  const parts: string[] = [];
  if (Array.isArray(error.formErrors)) {
    for (const m of error.formErrors) {if (typeof m === 'string' && m) {parts.push(m);}}
  }
  if (error.fieldErrors && typeof error.fieldErrors === 'object') {
    for (const [field, messages] of Object.entries(error.fieldErrors)) {
      const list = Array.isArray(messages) ? messages.filter((m) => typeof m === 'string' && m) : [];
      if (list.length > 0) {parts.push(`${field}: ${list.join(', ')}`);}
    }
  }
  return parts.length > 0 ? parts.join('; ') : null;
}

export function errorMessage(err: unknown, fallback = 'Something went wrong. Please try again.'): string {
  try {
    const e = err as any;
    const apiError = e?.response?.data?.error;
    if (typeof apiError === 'string' && apiError.trim()) {return clamp(apiError.trim());}
    if (apiError && typeof apiError === 'object') {
      const text = fromValidation(apiError);
      if (text) {return clamp(text);}
    }
    if (e?.code === 'ECONNABORTED') {return 'The server did not answer in time. Please try again.';}
    if (!e?.response && (e?.message === 'Network Error' || e?.request)) {
      return 'Cannot reach the server. Check your connection and try again.';
    }
    if (typeof e?.response?.status === 'number' && e.response.status >= 500) {
      return 'The server had a problem. Please try again in a moment.';
    }
  } catch {
    // fall through to the fallback
  }
  return fallback;
}
