# Countersign app

The iPhone app: it gets the buzz, shows you the request and signs your answer with Face ID.

```sh
flutter test   # crypto against ../spec/vectors.json
flutter run    # on a real iPhone (the Secure Enclave and push need one)
```

The signing key lives in the Secure Enclave (`ios/Runner`, Swift), the encryption key in the Keychain. See
[`../spec/protocol.md`](../spec/protocol.md) for how it all fits together.
