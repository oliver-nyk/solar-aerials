# Wallpaper Scheduler

**English** · [简体中文](README.zh-CN.md)

Schedule macOS aerial wallpapers and screen savers around local sunrise and sunset or at times you choose.

[Download for macOS](https://github.com/oliver-nyk/wallpaper-scheduler/releases/latest) · [Changelog (Chinese)](CHANGELOG.md)

## Get started

Wallpaper Scheduler supports macOS 14 Sonoma and later. The universal build runs on Apple silicon and Intel Macs running a supported macOS version. The settings window uses native Liquid Glass controls on macOS 26 and later, with standard controls on macOS 14 and 15.

1. If Solar Aerials or an earlier version is running, quit it from the menu bar. Unzip the download and open **Wallpaper Scheduler.app**. If location access hasn’t been granted, macOS will ask when you first open the app. Choose an aerial collection from the **Landscape** menu in the upper-right corner of Settings.
2. In **System Settings → Wallpaper**, select an Apple aerial from one of the collections offered in the app.
3. Turn on **Automatically Switch Wallpaper** and choose **Sunrise and Sunset** or **Custom Times** under **Schedule**.

Available collections and scenes come from the Apple aerial catalog on your Mac. They vary by macOS version and can include Golden Gate Bridge, Lake Tahoe, and Sequoia National Park. A collection can work with a single scene. If no collections appear, open **System Settings → Wallpaper** to load the catalog and return to the app.

The app follows your macOS language settings. It supports English, Simplified Chinese, and Traditional Chinese, and defaults to English for other languages. Reopening the app brings you back to the running instance. If an older copy still starts at login, disable its login item in System Settings and enable **Launch at Login** in Wallpaper Scheduler.

## Location access

macOS remembers your location permission. If you previously denied access, use **Open Location Settings** and go to **Privacy & Security → Location Services** to change it.

If access is enabled but macOS can’t find your location, turn on Wi-Fi and select **Retry Location**. You can also choose **Use Time Zone Estimate** to approximate sunrise and sunset from a representative city in your Mac’s time zone. The estimate uses local time-zone data. The app uses the location reported by macOS when it becomes available again.

## Switching times

- **Custom Times** lets you set a start time for each scene under **Edit Times…**. Uncheck scenes you want to skip, keeping at least one enabled. Times are saved per collection and repeat daily in your Mac’s local time. This mode works without location access.
- **Sunrise and Sunset** uses solar times for your Mac’s location. Golden Gate Bridge changes at sunrise, about 30 minutes before sunset, at sunset, and at the end of civil twilight. For collections with separate morning and daytime scenes, the morning scene starts at sunrise and the daytime scene generally begins an hour later. If a scene is missing from a collection, the current scene stays in place until the next available scheduled scene. The app calculates solar times locally using [NOAA’s solar position equations](https://gml.noaa.gov/grad/solcalc/solareqns.PDF).

## Aerial downloads

Each scene card shows whether the video is **Not Downloaded**, **Downloading**, or **Available**. Download a single scene from its card, or select **Download Missing Videos…** to get all missing videos for the current schedule. The confirmation shows the estimated size when Apple provides it. Downloads begin after you confirm.

Videos download from Apple into the macOS aerial cache and can be shared by the wallpaper and screen saver. If the cache is protected, a download URL is unavailable, or a download fails, use **Open Wallpaper Settings** to get the aerial in System Settings. The current wallpaper stays in place when a scheduled video is missing.

## Menu bar and screen saver

Wallpaper Scheduler runs in the menu bar by default and keeps switching scenes when you close its window. Select **Open Settings…** from the menu bar icon to reopen it, or turn on **Show in Dock** to give it a Dock icon.

**Sync Screen Saver** is enabled by default. Your wallpaper and screen saver can then follow the same schedule and use the same Apple aerial. Choose a supported aerial in System Settings first. Turn off synchronization to choose a separate screen saver. macOS controls when the screen saver starts.

The app updates the native aerial selection in macOS’s wallpaper configuration so the system can play the animation. macOS updates may affect this undocumented interface.

## Build from source

With Xcode and the macOS 26 SDK or later installed, run:

```sh
bash ./build.sh
```

The build creates `build/Wallpaper Scheduler.app` with a local ad-hoc signature. The app icon, two overlapping landscape cards showing day and night, is bundled as `Resources/AppIcon.icns`.
