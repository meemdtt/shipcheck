# Settings in git, keys in env files

IDs, names, URLs, images and colors live in the committed `flavor_guard.yaml`, so a wrong server URL shows up in review. Keys live in `env/<environment>.env`, which is not committed; only key names are, in `env/.env.example`. The CLI reads the env files itself, so no dotenv package is needed.

This protects the repo, not the app: anything packed into an app can be extracted. Real secrets belong on a server.
