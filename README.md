# PomodoroBar

A customisable focus timer that lives in your Mac’s menu bar. Start a session, close the Liquid Glass panel and keep an eye on the countdown while you work. You can play YouTube ambience, loop a favourite MP3 during each session or work in silence.

**[Download PomodoroBar for Apple silicon](https://github.com/Dyanmiccode/PomodoroBar/releases/latest)** · Requires macOS 26 or later

## Install

1. Under **Assets**, download the ZIP labelled **macOS-arm64**.
2. Unzip it and drag **PomodoroBar.app** into Applications.
3. Open the app and look for the countdown in the menu bar. PomodoroBar has no Dock icon.

The app is ad hoc signed and has no Apple notarisation. macOS may block the first launch. You can also build it locally using the instructions below.

## Set up a session

Use the **Focus** stepper to choose 1–180 minutes. The default is 25 minutes. Hold a stepper button to adjust quickly. Reset an unfinished session before changing its length. The app remembers your choice.

Select **YouTube** or right-click the timer and choose **YouTube URL…**. Paste a video link, choose **Load video**, then start the timer. Keep the player window open. If autoplay is blocked, click Play inside the video. Closing the window clears the selection. YouTube needs internet access and some videos restrict embedded playback. Loading a link connects to YouTube.

Choosing a video replaces your saved MP3 selection. Choosing an MP3 closes the video.

## Use the timer

| Action | What happens |
| --- | --- |
| Click the countdown | Open the timer, progress bar and music controls. |
| Right-click or Control-click | Open the shortcut menu for timer controls, music and Quit. |
| Start, Pause or Resume | The countdown and music start or pause together. |
| Reset | Return to your chosen duration and rewind the track. |
| Choose MP3… | Pick a local file. The app remembers its location and loops it during sessions. |
| Mute music | Silence the music while keeping the completion beep. |
| Remove music | Forget the track and leave the original file on disk. |

When the timer reaches zero, the music stops and your Mac plays an alert. Click **Start again** when you’re ready for another session. If you move or rename your MP3, choose it again.

## Build from source

On an Apple silicon Mac with the macOS 26 SDK and Swift compiler installed, run these commands in Terminal.

```sh
git clone https://github.com/Dyanmiccode/PomodoroBar.git
cd PomodoroBar
./build.sh
open PomodoroBar.app
```

The build script compiles the Swift source, creates the app bundle and signs it locally. It uses Apple frameworks only.
