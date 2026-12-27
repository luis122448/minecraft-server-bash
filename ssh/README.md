# SSH key for the reverse tunnel

Place the private key used to reach the remote VM in this directory as `key.pem` (it is git-ignored):

```bash
cp /path/to/key.pem ./ssh/key.pem
chmod 600 ./ssh/key.pem
```
