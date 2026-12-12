# Remote ONN File Manager

Copy files and folders from a Windows PC to an onn (or other Google TV) streaming device over your
home network, and browse or delete what is on it.

This is an unofficial hobby project. It is not affiliated with or endorsed by Walmart, onn or Google.

## What you need

- A Windows 10 or 11 PC.
- An onn or other Google TV device on the same home network.
- This app: [download it as a ZIP](https://github.com/infernoxxx/Remote-ONN-File-Manager/archive/refs/heads/main.zip).
- adb, Google's tool for talking to the device: [SDK Platform Tools for Windows](https://dl.google.com/android/repository/platform-tools-latest-windows.zip)
  ([about this download](https://developer.android.com/tools/releases/platform-tools)).

Nothing has to be installed. If you were given a ZIP that already has adb.exe in src\platform-tools,
skip step 2 below.

## Setup on the PC

1. Download the app ZIP and unzip it somewhere, such as Documents.
2. Download SDK Platform Tools and unzip it. In the app folder, create src\platform-tools and copy
   these three files into it: adb.exe, AdbWinApi.dll, AdbWinUsbApi.dll.
3. Run "Remote ONN File Manager.cmd". If Windows warns you, choose "More info" then "Run anyway".

## Setup on the onn

1. Settings > System > About, and click "Android TV OS build" seven times.
2. Settings > System > Developer options, turn on USB debugging (or Network debugging).
3. Find the IP address (see below).

Menu names can differ a little between devices.

## Finding the onn's IP address

On the onn:

1. From the home screen, open Settings (the gear icon).
2. Open "Network & Internet".
3. Select the network you are connected to (your Wi-Fi name, or Ethernet).
4. Note the "IP address". It looks like 192.168.1.50. In the app, type it as 192.168.1.50:5555.

Or look in your router's list of connected devices for the onn.

The address can change after a restart. To keep it the same, reserve it for the onn in your router's
settings (often called "DHCP reservation").

## First connection

1. Type the address in the "onn address" box with ":5555" on the end.
2. Press "Browse onn". Accept the prompt that appears on the TV, then press "Refresh".
3. The app remembers the address once it has connected.

Files go to the Movies folder on the onn itself. To use a USB drive instead, open it in
"Browse onn" and press "Send to this folder".

## Sending

1. Drag files or folders into the window, or use "Add files..." / "Add folder...".
2. Check the "Folder" box. That is where they will go.
3. Press "Send". Items are copied one at a time.

- A folder arrives as a folder inside the destination.
- If something with the same name exists, you are asked before it is overwritten.
- "Cancel" stops the copy. A partial copy may be left behind; sending again overwrites it.
- "Remove" takes items off the list. It does not delete any file.
- A failed copy is retried once. Press "Send" again to retry anything marked Failed.

## Browsing

- Double-click a folder to open it. "Up folder" (or Backspace) goes back a level.
- The top level lists "Internal storage" and any USB drive.
- "USB drive" opens the drive plugged into the onn, "Internal" the onn's own storage.
- Type a path in the box and press Enter to go there. F5 refreshes.
- "Folder sizes" adds up the size of each folder shown.
- "Send to this folder" makes the current folder the destination.

## Deleting

- Select items (Ctrl or Shift for several), then "Delete..." or the Del key.
- You see what will be removed and must confirm. There is no recycle bin: it is permanent.
- Deleting a folder deletes everything inside it.
- Whole drives and the "Android" system folder cannot be deleted from this app.

## Safety

- Debugging lets an approved computer control the onn. Only accept the TV prompt for your own PC,
  and only use this on a network you trust.
- Turn debugging off on the onn when you no longer need it.
- Only run a copy of this app that came from someone you trust.
- adb keeps running in the background after you close the app. Restarting the PC stops it.

## If it can't connect

- Check the address box. The onn's address can change. Keep ":5555" on the end.
- Restart the onn and check debugging is still on.

## Files the app creates

- data\settings.json: your saved address and folder.
- data\push.log: a record of transfers and deletions, including file names.
