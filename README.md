# Casal Català Tokyo platform

The website and board workspace of Casal Català Tokyo, a small association of Catalans and friends of Catalonia in Japan, run by volunteers.
An activity is written once, and the website, calendar, sign-ups, messages and accounts come from it.

*La web i l'espai de treball de la junta del Casal Català Tokyo.*

It is a Ruby on Rails application with SQLite. The site is in Catalan and Japanese.

## Run it

You need the Ruby of `.ruby-version`, libvips with the HEVC decoder of libheif (`libheif-plugin-libde265` in Debian and Ubuntu), and Chrome for the browser tests.

```sh
bin/setup   # installs the gems, turns on the git hooks, prepares the database, starts the server
bin/ci      # every check and test
```

The site is then at <http://localhost:3000>.

## Put it on a server

[docs/first_start.md](docs/first_start.md) has the first start, the restore and what to do when a step stops.

## Contribute

Read [AGENTS.md](AGENTS.md) first, whether you are a person or an agent. It says what never goes into this repository and how the code is laid out.

## Licence

The code is under the [MIT licence](LICENSE). The logo, photographs and texts are not: see [NOTICE](NOTICE).
