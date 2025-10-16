## Stealth Gov

Sybil-proof, coercion-resistant, privacy-preserving and passkey-friendly onchain voting system. The project integrates with [w3pk](https://github.com/w3hc/w3pk) which allows everyone to easily use passkeys to sign transactions, manage stealth addresses, ZK proofs and more.

- [**Live demo**](http://d2u.w3hc.org/voting)
- [**3 minutes video**](https://youtu.be/VzsFDnsIMtU)

The project includes: 

- [w3pk](https://github.com/w3hc/w3pk) (brand new SDK)
- [WebAuthn API](https://github.com/julienbrg/nestjs-webauthn) (implements WebAuthn workflow)
- [UI GitHub repository](https://github.com/julienbrg/d2u)

[Human Passport](https://passport.human.tech/) makes the system resistant to Sybil attacks.

## Install

```
forge build
```

## Test

```
forge test
```

## Deploy to Sepolia

```
forge script script/Deploy.s.sol:Deploy --rpc-url $SEPOLIA_RPC_URL --private-key $PRIVATE_KEY --broadcast --verify
```

## Latest Sepolia Deployment

- MockSBT: [0x0efc9C0D41ff11A272112594f1721EcAE0980C55](https://sepolia.etherscan.io/address/0x0efc9C0D41ff11A272112594f1721EcAE0980C55#code)
- MockGroth16Verifier: [0xd69b90ca86d523F733e91fE638D6141ba7109249](https://sepolia.etherscan.io/address/0xd69b90ca86d523F733e91fE638D6141ba7109249#code)
- StealthGov: [0x895E901d59D1818a3b2994dF63a5b6077B7D1c2e](https://sepolia.etherscan.io/address/0x895E901d59D1818a3b2994dF63a5b6077B7D1c2e#code)

## Support

You can reach out to [Julien](https://github.com/julienbrg) on [Farcaster](https://warpcast.com/julien-), [Element](https://matrix.to/#/@julienbrg:matrix.org), [Status](https://status.app/u/iwSACggKBkp1bGllbgM=#zQ3shmh1sbvE6qrGotuyNQB22XU5jTrZ2HFC8bA56d5kTS2fy), [Telegram](https://t.me/julienbrg), [Twitter](https://twitter.com/julienbrg), [Discord](https://discordapp.com/users/julienbrg), or [LinkedIn](https://www.linkedin.com/in/julienberanger/).

## Credits

The contracts were forked from [Aave V3 Core (v1.19.0)](https://github.com/aave/aave-v3-core/releases/tag/v1.19.0)

<img src="https://bafkreid5xwxz4bed67bxb2wjmwsec4uhlcjviwy7pkzwoyu5oesjd3sp64.ipfs.w3s.link" alt="built-with-ethereum-w3hc" width="100"/>