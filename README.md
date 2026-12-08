# Google Pay Decryptor

[![GoDoc](https://pkg.go.dev/badge/github.com/moov-io/google-pay-decryptor.svg)](https://pkg.go.dev/github.com/moov-io/google-pay-decryptor)

**Status:** This library has not been through a formal code review. Review the code before you use it in production.

This library verifies Google Pay token signatures, decrypts encrypted Google Pay messages, and returns the data in the Google Pay format. It requires **Go 1.26 or later**.

The Go API is in [`decrypt`](https://pkg.go.dev/github.com/moov-io/google-pay-decryptor/decrypt).

This repository is a fork of [M1crogravity/google-pay-decryptor](https://github.com/M1crogravity/google-pay-decryptor). The upstream module path is `github.com/m1crogravity/google-pay-decryptor`. Use `github.com/moov-io/google-pay-decryptor` for this fork. Compared with the upstream library (Go 1.17, v0.1.x), this fork adds:

- Fetch of test and production Google root signing keys (`NewWithRootKeysFromGoogle`)
- Multiple private keys and key identifiers for annual key rotation
- The [`testtoken`](https://pkg.go.dev/github.com/moov-io/google-pay-decryptor/testtoken) package for local ECv2 test tokens

**Google Pay documentation**

- [Payment data cryptography](https://developers.google.com/pay/api/web/guides/resources/payment-data-cryptography)
- [Google Pay response objects](https://developers.google.com/pay/api/web/reference/response-objects)
- [Google Pay Web overview](https://developers.google.com/pay/api/web/overview)

Some older Google Pay processor implementation pages return HTTP 404 for users who do not have partner access. Use the public [payment data cryptography](https://developers.google.com/pay/api/web/guides/resources/payment-data-cryptography) guide for [key generation](https://developers.google.com/pay/api/web/guides/resources/payment-data-cryptography#using-openssl) and [key rotation](https://developers.google.com/pay/api/web/guides/resources/payment-data-cryptography#key-rotation).

## Security

Report security issues in this project to [security@moov.io](mailto:security@moov.io). See the [security policy](https://github.com/moov-io/google-pay-decryptor/security/policy).

## Prerequisites

- Go 1.26 or later
- To generate keys with the script in this repository: `openssl` and `xxd`

This library uses [Tink](https://github.com/tink-crypto/tink-go), which Google recommends for payment method token cryptography. The Go Tink library does not include every function that the Java Tink library provides.

## Types

There are two main types in the library:

1. Token — encrypted payload from Google Pay
   - `var input types.Token`
   - [Payment method token structure](https://developers.google.com/pay/api/web/guides/resources/payment-data-cryptography#payment-method-token-structure)
2. Decrypted — decrypted payload
   - `var output types.Decrypted`
   - [Encrypted message structure](https://developers.google.com/pay/api/web/guides/resources/payment-data-cryptography#encrypted-message)
   - [Decrypted card payment method structure](https://developers.google.com/pay/api/web/guides/resources/payment-data-cryptography#card)
   - When more than one private key is loaded, `output.KeyIdentifier` is set to the identifier of the key that decrypted the payload (for example `"primary"` or `"secondary_key"`). This field is not part of the Google payload and is omitted from JSON.

The sample token below is an illustrative example from the Google Pay documentation. It is expired. It does not decrypt: signature verification of the intermediate signing key fails.

```json
{
  "protocolVersion":"ECv2",
  "signature":"MEQCIH6Q4OwQ0jAceFEkGF0JID6sJNXxOEi4r+mA7biRxqBQAiAondqoUpU/bdsrAOpZIsrHQS9nwiiNwOrr24RyPeHA0Q\u003d\u003d",
  "intermediateSigningKey":{
    "signedKey": "{\"keyExpiration\":\"1542323393147\",\"keyValue\":\"MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE/1+3HBVSbdv+j7NaArdgMyoSAM43yRydzqdg1TxodSzA96Dj4Mc1EiKroxxunavVIvdxGnJeFViTzFvzFRxyCw\\u003d\\u003d\"}",
    "signatures": ["MEYCIQCO2EIi48s8VTH+ilMEpoXLFfkxAwHjfPSCVED/QDSHmQIhALLJmrUlNAY8hDQRV/y1iKZGsWpeNmIP+z+tCQHQxP0v"]
  },
  "signedMessage":"{\"tag\":\"jpGz1F1Bcoi/fCNxI9n7Qrsw7i7KHrGtTf3NrRclt+U\\u003d\",\"ephemeralPublicKey\":\"BJatyFvFPPD21l8/uLP46Ta1hsKHndf8Z+tAgk+DEPQgYTkhHy19cF3h/bXs0tWTmZtnNm+vlVrKbRU9K8+7cZs\\u003d\",\"encryptedMessage\":\"mKOoXwi8OavZ\"}"
}
```

Example of a decrypted payload (values are illustrative):

```json
{
  "messageId": "some-message-id",
  "messageExpiration": "1759309000000",
  "paymentMethod": "CARD",
  "paymentMethodDetails": {
    "authMethod": "PAN_ONLY",
    "pan": "1111222233334444",
    "expirationMonth": 10,
    "expirationYear": 2025
  },
  "gatewayMerchantId": "exampleGatewayMerchantId"
}
```

## Setup

Load the following information:

1. [Google root signing keys](https://developers.google.com/pay/api/web/guides/resources/payment-data-cryptography#root-signing-keys)
2. [Private key](https://developers.google.com/pay/api/web/guides/resources/payment-data-cryptography#using-openssl)
3. Recipient ID, with a required prefix. The public cryptography guide uses [`merchant:<merchantId>`](https://developers.google.com/pay/api/web/guides/resources/payment-data-cryptography#signature). Use:
   - `merchant:<merchantId>` for a direct merchant integration. `<merchantId>` is the merchant ID from the Google Pay & Wallet Console.
   - `gateway:<gatewayId>` for a processor or gateway integration.
   - If you omit the prefix, signature verification fails with `failed to verify signature: ecdsa_verifier: invalid signature`.

## Install

```
go get github.com/moov-io/google-pay-decryptor/decrypt
go mod tidy
```

`go get` of the module root alone can leave a missing `go.sum` entry until you run `go mod tidy`.

## Usage

The following program verifies and decrypts a Google Pay token. Replace the file paths, recipient ID, and gateway merchant ID with your values. The private key file (`pk8.pem`) is a base64-encoded PKCS #8 DER key, not a PEM file.

```go
package main

import (
	"encoding/json"
	"log"
	"os"

	"github.com/moov-io/google-pay-decryptor/decrypt"
	"github.com/moov-io/google-pay-decryptor/decrypt/types"
)

func main() {
	var input types.Token

	payloadJSON, err := os.ReadFile("token.json")
	if err != nil {
		log.Fatalf("read token: %v", err)
	}
	if err := json.Unmarshal(payloadJSON, &input); err != nil {
		log.Fatalf("unmarshal token: %v", err)
	}

	privateKeyBytes, err := os.ReadFile("pk8.pem")
	if err != nil {
		log.Fatalf("read private key: %v", err)
	}

	// NewWithRootKeysFromGoogle fetches root keys once. It does not refresh them later.
	// Use decrypt.EnvironmentProduction for production root keys.
	decryptor, err := decrypt.NewWithRootKeysFromGoogle(decrypt.EnvironmentTest, "gateway:exampleGatewayId", string(privateKeyBytes))
	if err != nil {
		log.Fatalf("create decryptor: %v", err)
	}

	// DecryptWithMerchantId also checks that the decrypted gatewayMerchantId matches.
	// Use decryptor.Decrypt(input) if you do not need that check.
	output, err := decryptor.DecryptWithMerchantId(input, "exampleGatewayMerchantId")
	if err != nil {
		log.Fatalf("decrypt: %v", err)
	}

	prettyOutput, err := json.MarshalIndent(output, "", "  ")
	if err != nil {
		log.Fatalf("format output: %v", err)
	}
	log.Printf("Decrypted token:\n%s", prettyOutput)
	log.Printf("Key identifier: %s", output.KeyIdentifier)
}
```

Decryption fails if the payload is invalid, the key is wrong, or the message is expired.

## API

### Environments and constructors

- `decrypt.EnvironmentTest` and `decrypt.EnvironmentProduction` select the Google root signing key URL.
- `NewWithRootKeysFromGoogle(environment, recipientId, privateKey)` fetches the root keys for that environment, then builds a decryptor. The first private key is stored with the identifier `"primary"`.
- `FetchGoogleRootKeys(environment)` fetches the root key document once and returns the bytes. Google recommends that you cache `keys.json`. Pass the cached bytes to `New`.
- `New(rootKeys, recipientId, privateKey)` builds a decryptor from keys you already have. It does not use the network.
- `NewGooglePayDecryptor()` reads `ROOTKEYS`, `RECIPIENTID`, and `PRIVATEKEY` from the environment. `ROOTKEYS` is the root key JSON document. `RECIPIENTID` must include the `merchant:` or `gateway:` prefix. `PRIVATEKEY` is the base64-encoded PKCS #8 private key. If any of these values is empty, the function returns an error.

`NewWithRootKeysFromGoogle` and `FetchGoogleRootKeys` fetch the root keys once. The decryptor does not refresh or rotate those root keys later. To use a newer document, fetch the keys again and construct a new decryptor with `New`.

Example with cached root keys and `Decrypt`:

```go
package main

import (
	"encoding/json"
	"log"
	"os"

	"github.com/moov-io/google-pay-decryptor/decrypt"
	"github.com/moov-io/google-pay-decryptor/decrypt/types"
)

func main() {
	rootKeys, err := decrypt.FetchGoogleRootKeys(decrypt.EnvironmentProduction)
	if err != nil {
		log.Fatalf("fetch root keys: %v", err)
	}
	// Persist rootKeys if you want to reuse them without another HTTP fetch.

	privateKeyBytes, err := os.ReadFile("pk8.pem")
	if err != nil {
		log.Fatalf("read private key: %v", err)
	}

	payloadJSON, err := os.ReadFile("token.json")
	if err != nil {
		log.Fatalf("read token: %v", err)
	}
	var input types.Token
	if err := json.Unmarshal(payloadJSON, &input); err != nil {
		log.Fatalf("unmarshal token: %v", err)
	}

	decryptor := decrypt.New(rootKeys, "merchant:exampleMerchantId", string(privateKeyBytes))
	output, err := decryptor.Decrypt(input)
	if err != nil {
		log.Fatalf("decrypt: %v", err)
	}
	log.Printf("Key identifier: %s", output.KeyIdentifier)
}
```

### Decrypt and DecryptWithMerchantId

- `Decrypt(token)` verifies the signature, decrypts the message, rejects an expired message, and sets `KeyIdentifier`.
- `DecryptWithMerchantId(token, merchantId)` calls `Decrypt`, then checks that the decrypted `gatewayMerchantId` field equals `merchantId`. If the field is missing or different, it returns a merchant ID mismatch error.

Google's public examples include `gatewayMerchantId`. Use `Decrypt` when you do not need that extra check.

### Key rotation helpers

During annual key rotation, keep both the old key and the new key active until Google confirms that the new public key is in use. The decryptor tries each active key in order until one succeeds. The returned `Decrypted` value has `KeyIdentifier` set to the key that succeeded.

```go
if err := decryptor.AddPrivateKey(string(privateKeyBytes2), "old_key"); err != nil {
	log.Fatalf("add private key: %v", err)
}

if err := decryptor.SetPrivateKeyActive("old_key", false); err != nil {
	log.Fatalf("set key active: %v", err)
}

active := decryptor.GetActivePrivateKeys()
log.Printf("active keys: %d", len(active))
```

`AddPrivateKey` returns an error for an empty key, an empty identifier, a duplicate identifier (for example `duplicate identifier: primary`), or a key that is not valid PKCS #8.

`SetPrivateKeyActive` returns an error if the identifier is not found. `GetActivePrivateKeys` returns the keys whose `IsActive` flag is true.

## Local testing

The `testtoken` package generates valid ECv2 tokens with self-signed test keys. `DefaultConfig()` provides matching root keys, a recipient private key, a recipient ID (`merchant:12345678901234567890`), and a gateway merchant ID. Do not use these keys outside of tests.

```
go get github.com/moov-io/google-pay-decryptor/decrypt
go get github.com/moov-io/google-pay-decryptor/testtoken
go mod tidy
```

```go
package main

import (
	"encoding/json"
	"log"

	"github.com/moov-io/google-pay-decryptor/decrypt"
	"github.com/moov-io/google-pay-decryptor/testtoken"
)

func main() {
	cfg := testtoken.DefaultConfig()
	gen, err := testtoken.NewGenerator(cfg)
	if err != nil {
		log.Fatalf("create generator: %v", err)
	}

	token, err := gen.Generate(testtoken.PaymentData{
		PAN:             "4111111111111111",
		ExpirationMonth: 12,
		ExpirationYear:  2027,
		AuthMethod:      "PAN_ONLY",
		CardNetwork:     "VISA",
	})
	if err != nil {
		log.Fatalf("generate token: %v", err)
	}

	decryptor := decrypt.New([]byte(cfg.RootKeysJSON), cfg.RecipientID, cfg.RecipientPrivateKey)
	output, err := decryptor.DecryptWithMerchantId(token, cfg.GatewayMerchantID)
	if err != nil {
		log.Fatalf("decrypt: %v", err)
	}

	pretty, err := json.MarshalIndent(output, "", "  ")
	if err != nil {
		log.Fatalf("format output: %v", err)
	}
	log.Printf("Decrypted token:\n%s", pretty)
	log.Printf("Key identifier: %s", output.KeyIdentifier)
}
```

## Key generation

The `./key_generation/generate_key.sh` script creates a key pair in the format that Google describes in [Using OpenSSL](https://developers.google.com/pay/api/web/guides/resources/payment-data-cryptography#using-openssl).

Prerequisites: `openssl` and `xxd`. The script fails if either command is missing, and it fails if the public key is not 88 base64 characters (65 decoded bytes).

The script does not delete or overwrite existing keys. Pass an output directory and an optional name:

```
./key_generation/generate_key.sh
./key_generation/generate_key.sh keys rotation_2026
```

The first command writes `keys/key.pem`, `keys/publicKey.txt`, `keys/pk8.pem`, and `keys/publicKey.txt.sha256.txt`. The second command writes `keys/rotation_2026.pem`, `keys/rotation_2026_publicKey.txt`, `keys/rotation_2026_pk8.pem`, and `keys/rotation_2026_publicKey.txt.sha256.txt`. If a target file already exists, the script exits with an error.

`pk8.pem` (and `*_pk8.pem`) contains a base64-encoded PKCS #8 DER private key, not PEM. After you generate a new public key, send it to Google for registration. Keep the previous private key available until rotation is complete.

## Testing key rotation with Google

Google can provide payloads for registration tests, both valid and invalid. Use the tests in `./registration` to try those payloads.

Prepare these inputs before you run the tests:

- `keys/pk8.pem` — primary private key
- `keys/pk8_2.pem` — optional second key. Tests that need this file skip if it is missing.
- `keys/pk8_bad.pem` and `keys/pk8_bad2.pem` — invalid keys for negative tests
- In `registration/google_registration_test.go`, set `testPayloadJSON`, `googleRegistrationTestPayload1`, and `googleRegistrationTestPayload2` to the payloads from Google. Tests skip when a payload is empty.
- In the same file, change `googleRegTestGatewayID` (currently `"moov"`) to your gateway ID. The tests build the recipient ID as `"gateway:"` plus that value. Switch the environment constant if you need production root keys.

Set `TEST_NEW_KEYS_AND_PAYLOADS_FROM_GOOGLE=true` when you run the Google registration tests:

```
TEST_NEW_KEYS_AND_PAYLOADS_FROM_GOOGLE=true go test -v ./registration
```

If the environment variable is not set, or if the payload constants and key files are empty or missing, the tests skip and `go test` still reports success (`ok`).

Do not commit private keys or live payloads.

The Google processor token-generator page is not publicly available. For local tokens that do not require a Google account, use the `testtoken` package above.

## Authors

* **Zhuman Rakhat** — initial work. The earlier repository at `https://github.com/zethuman/google-pay-decryptor` is no longer available (HTTP 404). The author remains on GitHub as [zethuman](https://github.com/zethuman).
* **Naidenko Dmytro** — [M1crogravity/google-pay-decryptor](https://github.com/M1crogravity/google-pay-decryptor), the immediate upstream of this fork.

## License

This project is licensed under the MIT License. See the [LICENSE](LICENSE) file for details.

All copyright notices have been kept, as required by the MIT license.
