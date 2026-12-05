# Uptime Kuma

The root CA is synced from the `root.crt` attachment of the 1Password
`sslcert-rootca` item through `onepassword-labk8s`. Node.js adds it to its
normal trusted certificates using `NODE_EXTRA_CA_CERTS`.

Node.js reads this certificate at startup. Reloader restarts the deployment
when External Secrets syncs a change to the `root-ca` Secret.
