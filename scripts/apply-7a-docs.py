#!/usr/bin/env python3
"""Documents refresh-token rotation, logout and rate limiting in README.md and CHANGELOG.md. Safe to run twice."""
import re
done = []
p = "README.md"; s = open(p).read(); o = s
s = s.replace("| POST | `/auth/refresh` | Exchange a refresh token for a new access token |",
"| POST | `/auth/refresh` | Exchange a refresh token for a new access token **and a new refresh token** (each refresh token works once) |\n| POST | `/auth/logout` | End this session: revokes the refresh token in the body (always 204) |\n| POST | `/auth/logout-all` | End every session of the signed-in user (requires a bearer token) |")
if "Rate limits" not in s and "### Core Service (" in s:
    s = s.replace("### Core Service (", "Rate limits (per pod, 15-minute window, answered with `429` and `Retry-After`): 30 register/login requests per client address, 5 failed logins per e-mail address, 60 refresh requests per client address. Tune with `RATE_LIMIT_AUTH_PER_IP`, `RATE_LIMIT_LOGIN_FAILURES_PER_EMAIL`, `RATE_LIMIT_REFRESH_PER_IP`, `RATE_LIMIT_WINDOW_MS`. If a rotated refresh token is replayed more than 30 seconds after its rotation, every session of that user is ended.\n\n### Core Service (", 1)
if s != o: open(p, "w").write(s); done.append(p)
p = "CHANGELOG.md"; s = open(p).read(); o = s
if "Refresh tokens rotate" not in s:
    s = s.replace("## [Unreleased]\n\n### Added\n", "## [Unreleased]\n\n### Added\n- Refresh tokens rotate: every refresh returns a new refresh token and retires the old one; replaying an old one ends\n  all sessions of that user. `POST /auth/logout` and `/auth/logout-all`. Rate limits on register, login (also per\n  e-mail address) and refresh. The mobile app keeps the new token and logs out on the server too.\n", 1)
if s != o: open(p, "w").write(s); done.append(p)
print("changed: " + (", ".join(done) if done else "nothing, already up to date"))
