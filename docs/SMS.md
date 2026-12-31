# SMS login

A signed-in user can link a phone number to the account; afterwards the app can sign in with a six-digit code sent
by SMS, as a second way next to the password. The feature is behind the flag `sms_login` (Helm `features`), so it is
off wherever it is not switched on: staging has it with the fake provider, production stays off until a real
provider is chosen.

## Endpoints (auth-service, under `/auth`)

| Endpoint | Who | What |
|---|---|---|
| `POST /phone {phone}` | signed in | sends a code to link the number (always 202) |
| `POST /phone/verify {phone, code}` | signed in | stores the number; the user shows `phoneLast4` |
| `DELETE /phone` | signed in | removes the number (409 if the account has no password) |
| `POST /sms/request {phone}` | anyone | sends a login code if the number is linked (always 202) |
| `POST /sms/verify {phone, code}` | anyone | returns `{user, tokens}` like `/login` |

Numbers are international (`+4915112345678`); spaces and dashes are removed, a number without `+` is refused.

## Rules

- A code has 6 digits, lives 5 minutes, works once and is replaced when a new one is requested.
- 5 wrong guesses kill the code. The attempt is counted in the database, so parallel guesses do not help.
- A new code for the same number is not sent within 60 seconds.
- Rate limits: `RATE_LIMIT_SMS_PER_IP` (20) and `RATE_LIMIT_SMS_PER_PHONE` (5) per window.
- Only a keyed hash of the code is stored (key derived from `JWT_REFRESH_SECRET`; no extra secret).
- The answers never tell whether a number is known: unknown numbers and numbers of other accounts get the same
  202 and no SMS. A provider failure is logged (provider name only, never number, text or credentials) and answered
  the same way.

## Choosing and changing the provider

The service only knows the interface in `src/sms/types.ts` (`send({to, text})`). The provider is chosen with
`SMS_PROVIDER` and built once at start-up, so a wrong setting stops the pod and the deploy rolls back.

1. **`fake`** (default): sends nothing, writes the message to the log. In production it refuses to start unless
   `SMS_ALLOW_FAKE=true`.
2. **`http`**: any provider that sends an SMS through an HTTP call, with settings only:

   | Setting | Meaning |
   |---|---|
   | `SMS_HTTP_URL` | the provider's URL (https in production) |
   | `SMS_HTTP_METHOD` | default `POST` |
   | `SMS_HTTP_CONTENT_TYPE` | `json` (default) or `form` |
   | `SMS_HTTP_BODY` | template with `{{to}}`, `{{text}}`, `{{from}}` |
   | `SMS_HTTP_HEADERS` | JSON object, usually the credentials: **keep it in Vault** |
   | `SMS_FROM` | value for `{{from}}` |
   | `SMS_HTTP_TIMEOUT_MS` | default 5000 |

   Example for a provider that takes JSON and a bearer key:
   `SMS_HTTP_BODY={"to":"{{to}}","from":"{{from}}","message":"{{text}}"}`,
   `SMS_HTTP_HEADERS={"Authorization":"Bearer <key>"}`. Providers that need request signing or an SDK (not a plain
   header) need option 3.
3. **A new provider file**: write `src/sms/providers/<name>.ts` that returns an object with `name` and `send()`, add
   one `registerSmsProvider('<name>', factory)` line in `src/sms/index.ts`, add a test, select it with
   `SMS_PROVIDER=<name>`. Nothing else in the service changes.

### Switching to a real provider later

1. Put the credentials into Vault (for example in `kv/<env>/auth-service-secrets` as `SMS_HTTP_HEADERS`) and make
   the chart pass them as environment variables (the same way `JWT_ACCESS_SECRET` arrives).
2. In `deploy/auth-service/values-<env>.yaml` set `SMS_PROVIDER`, the non-secret `SMS_HTTP_*` settings and remove
   `SMS_ALLOW_FAKE`; turn the flag on with `features: {sms_login: true}`.
3. Deploy staging first, link a real number of your own, sign in, then production.

## Staging with the fake provider

```
kubectl logs deploy/auth-service -n car-tracker-staging | grep fake-sms
```

shows the latest messages with their codes.

## Not done yet

The mobile screens (link a number, sign in with a code) come with the next mobile milestone. Cost, sender names and
country rules depend on the provider; check them when you choose one.
