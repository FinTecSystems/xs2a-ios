# Changelog

## Unreleased

### Added

- `enableTelemetry` option in `XS2A.Configuration`. Telemetry events are only sent when it is `true`; the default is `false`.

### Changed

- On iOS 13 and later, requests (`/jsonp`) and telemetry events (`/event`) are encrypted in the "v2" hybrid format of the js-api: AES-256-GCM for the payload, RSA-OAEP (SHA-256) for the wrapped key. The backend already accepts both formats.
- On iOS 11 and 12, where CryptoKit is not available, the SDK keeps using the legacy format (AES-256-CBC, RSA PKCS#1 v1.5) as a fallback. It will be removed once the deployment target reaches iOS 13.
- `/jsonp` requests now contain `__xs2a_random`, a random integer between 100 and 999 that stays the same for the whole session, like in the js-api. Telemetry events do not contain it.
