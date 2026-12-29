# PrayerBar

Prayer times in your Mac's menu bar, for the Netherlands and Morocco.

PrayerBar shows the next prayer and a countdown at the top of your screen. It calculates the times on your Mac, so it needs no account and no internet connection.

![The PrayerBar panel](docs/panel.png)

## Features

- **Next prayer and countdown** in the menu bar. Click it to see today's times.
- **Color card at prayer time**, which also shows in Do Not Disturb. You can add an extra card 5 to 30 minutes before.
- **Adhkar card**, a small reminder every 5, 10, 15 or 30 minutes.
- **Your mosque's times:** adjust each prayer by a few minutes and add iqama times.
- **Dutch and Moroccan cities**, each in its own local time. You can also enter your own coordinates.

![The prayer card](docs/prayer-card.png)

![The adhkar card](docs/adhkar-card.png)

## Install

You need macOS 13 or newer.

1. Install Apple's command line tools, if you don't have them yet:

   ```
   xcode-select --install
   ```

2. Download the code: click **Code > Download ZIP** on this page and unzip it.
3. In Terminal, type `cd ` with a space after it, drag the unzipped folder into the window and press Enter. Then run:

   ```
   bash build.sh
   ```

The script builds the app, puts it in Applications and opens it. Look for the next prayer at the top right of your screen.

To start it with your Mac, add PrayerBar in **System Settings > General > Login Items**.

## Settings

Click the prayer time in the menu bar, then **Settings**.

| Setting | What it does |
| --- | --- |
| City | Choosing a city also picks its country's method and local time. The app starts with Rotterdam. |
| Method | Diyanet, Habous, Muslim World League, Egyptian Authority, ISNA, France or Umm al-Qura |
| Normal notification | A standard macOS notification at prayer time |
| Color card on screen | The large card at prayer time |
| Extra card before | An early reminder, 5 to 30 minutes ahead |
| Adhkar card | How often the small card appears, or Off |
| Match your mosque | Minutes to add to each prayer, and iqama times |

The cards are visible to others when you share your whole screen. Turn them off first if you don't want that.

## How accurate are the times?

**Always compare the times with your own mosque, especially when you are fasting.** These are calculations, not an official timetable.

| | Netherlands (Diyanet) | Morocco (Habous) |
| --- | --- | --- |
| Fajr | 18° | 19° |
| Sunrise | 7 min before the calculated sunrise | 3 min before |
| Dhuhr | Solar noon + 5 min | Solar noon + 5 min |
| Asr | Standard + 4 min | Standard |
| Maghrib | Sunset + 7 min | Sunset + 5 min |
| Isha | 16° | 17° |

- **Netherlands:** the angles and minutes were worked out by comparing with Diyanet's published 2026 tables. Outside summer, the times checked for Rotterdam, Schiedam and Amsterdam were within 1 minute.
- **Dutch summer:** from late April to late August the nights are too short for the normal rule, so Fajr and Isha follow a limit measured from the same tables. Few summer days were checked, so expect differences of a few minutes.
- **Morocco:** the five prayers were within about 2 minutes of published times on the days checked in eight cities. Al Hoceima, Nador and Tetouan were not checked.
- **Mosques differ.** Not every Dutch mosque follows Diyanet.

## Change the code

Everything is in `PrayerBar.swift`. Run `bash build.sh` again after a change. To add a city, add a line to `Country.all`. To add a dhikr, add one to `Dhikr.all`.

## About

PrayerBar is an independent project. It is not connected to Mawaqit, Diyanet or the Moroccan Ministry of Habous, and it does not use their services. The code was written with the help of Claude.

Released under the [MIT License](LICENSE).
