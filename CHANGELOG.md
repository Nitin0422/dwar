# Changelog

All notable changes to this project are documented in this file. The format is
based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this
project follows [Semantic Versioning](https://semver.org/).

## [0.1.0] - 2026-12-22

First release.

- `Dwar.enabled?(key, actor)` with five flag states: disabled, enabled,
  percentage, groups, and groups with a percentage.
- Stable percentage rollouts: the same user always gets the same answer.
- Admin UI for flags, groups, members and an audit trail, closed to everyone
  until `config.authorization` is set.
- Evaluation results cached for one request or job, for at most 10 seconds.
- `dwar:install` generator for migrations and a commented initializer.
- Supports Ruby 3.2 and later with Rails 7.1 to 8.1, tested on SQLite and
  PostgreSQL.

[0.1.0]: https://github.com/Nitin0422/dwar/releases/tag/v0.1.0
