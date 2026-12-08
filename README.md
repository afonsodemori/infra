# infra

Infrastructure-as-code for managing a multi-service production environment using Docker Compose and Nginx as a reverse proxy. Supports multiple deployment targets with shared service definitions.

Service status at: <https://status.afonso.dev>

## Docs

- [docs/architecture.md](docs/architecture.md): what's here (environments, services, nginx, commands, scripts, environment variables, devcontainer images)
- [docs/operations.md](docs/operations.md): runbooks. To set up a server, start at [Bootstrap a new server](docs/operations.md#bootstrap-a-new-server)
- [docs/decisions.md](docs/decisions.md): why things are the way they are
- [CLAUDE.md](CLAUDE.md): rules and conventions for changing the repo, for people and coding agents alike
- [docker/images/devcontainers/README.md](docker/images/devcontainers/README.md): using the devcontainer images

## License

[MIT](LICENSE)
