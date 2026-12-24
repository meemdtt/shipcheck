# flavor_guard example

Env files are not in git, so create them first. Any values will do:

```
# env/production.env and env/staging.env
MAPS_KEY=test
ANALYTICS_ID=test
```

Then:

```
dart run flavor_guard run staging debug
```
