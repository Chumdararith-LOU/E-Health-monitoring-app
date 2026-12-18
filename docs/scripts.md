# Scripts: `./ehealth.sh`

One command for the things you run by hand. Run it from the repo root. With no arguments it lists the areas.

```bash
./ehealth.sh dev ...      # the API and web portal on your PC
./ehealth.sh mobile ...   # build or run the phone app
./ehealth.sh aws ...      # the AWS deployment (not set up yet)
```

Add `help` after an area for its commands, for example `./ehealth.sh dev help`.

The scripts only save you from remembering commands. They don't change how the project builds or how CI runs.

## `dev`: run it on your PC

| Command                                   | What it does                                                                                                                      |
| ----------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------- |
| `./ehealth.sh dev start`                  | Start the API and the web portal in the background. The first run installs packages, creates `api/.env` and makes a demo database |
| `./ehealth.sh dev stop`                   | Stop both                                                                                                                         |
| `./ehealth.sh dev restart`                | Stop, then start                                                                                                                  |
| `./ehealth.sh dev status`                 | What is running, and the URLs. The `Phone` line is the address a phone on the same Wi-Fi uses                                     |
| `./ehealth.sh dev logs`                   | Follow the output. `logs api` or `logs web` for one of them                                                                       |
| `./ehealth.sh dev reset`                  | Delete the local database and fill it with demo data again. Asks first; `reset -y` skips the question                             |
| `./ehealth.sh dev admin <email> "<name>"` | Create an admin account. It asks for the password (12+ characters)                                                                |
| `./ehealth.sh dev phone`                  | Build and run the phone app against this PC                                                                                       |
| `./ehealth.sh dev check`                  | The checks to run before you push: API contract, types, tests, and the mobile checks if Flutter is installed                      |

After `start` you can open:

- Web portal: http://localhost:5173
- API health: http://localhost:3000/api/v1/health

Demo accounts (password `123456`): doctor `023 900 100`, admin `admin@ehealth.kh`, patient `012 345 678`.

### Good to know

- **Codes in the log.** With `MAIL_ENABLED=false` (the default), no email is sent. The verification and password reset codes are printed in the API log: `./ehealth.sh dev logs api`.
- **`reset` and `admin` stop the API for a moment.** The embedded database allows only one program at a time, so the script stops the API, does the job, and starts it again.
- **Where the files are.** Process ids and logs are in `.dev/` (ignored by git). The database is in `api/data/`.
- **Port already in use.** If `start` says a port is used by something else, stop that program, or change `PORT` in `api/.env`.
- **A real database.** If `api/.env` has `DATABASE_URL`, `reset` refuses to run, so it can't wipe a real database by mistake.

## `mobile`: the phone app

This is `mobile/build.sh`, and it also works on its own from the `mobile/` folder.

| Command                        | What it does                                                                |
| ------------------------------ | --------------------------------------------------------------------------- |
| `./ehealth.sh mobile apk dev`  | A debug APK that talks to this PC over Wi-Fi (the address is found for you) |
| `./ehealth.sh mobile apk prod` | A release APK that talks to the hosted API                                  |
| `./ehealth.sh mobile aab prod` | A release app bundle, for the Play Store                                    |
| `./ehealth.sh mobile run dev`  | Run on the connected phone (picked for you). Add `-d <device id>` to choose |
| `./ehealth.sh mobile connect <ip:port>` | Connect a phone over Wi-Fi after `adb pair`. The address is remembered, and `run` reconnects to it |

- The APK ends up in `mobile/build/app/outputs/flutter-apk/`.
- To change the addresses, copy `mobile/build.env.example` to `mobile/build.env` and edit it.
- `prod` must be an `https://` address. Set `PROD_API_URL` in `build.env`.
- A dev build remembers your PC's address from the moment it was built. If your Wi-Fi address changes, build again.
- Flutter has to be on your `PATH`. `flutter devices` lists connected phones.

To try the app on a phone:

```bash
./ehealth.sh dev start
./ehealth.sh mobile run dev -d <phone id>
```

## `aws`: the deployment

Not set up yet. It will have the same style: `up`, `stop`, `start`, `deploy`, `status`, `logs`, `admin <email>` and `down`.
