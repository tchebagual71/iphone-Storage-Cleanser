# Storage Cleanser

A simple iPhone app for freeing up storage without buying more iCloud space.

- **Quick clean-up** – finds exact duplicates, large videos, screenshots and screen
  recordings, shows how much space each takes, and removes the ones you tick.
- **Move photos to a drive** – a step-by-step guide that copies your original photos
  and videos to a USB drive plugged into the iPhone (or any folder in the Files app),
  checks every file arrived, and only then offers to clear them off the phone.

Everything happens on the device. Nothing is uploaded anywhere.

## Running it

1. Open `StorageCleanser.xcodeproj` in Xcode 16 or newer on a Mac.
2. Select the StorageCleanser target → Signing & Capabilities → pick your team
   (a free Apple ID works) and change the bundle identifier to something of your own.
3. Plug in an iPhone running iOS 17 or newer and press Run.

Use a real iPhone: the Simulator has only a handful of sample photos and no USB drives.

## Layout

- `StorageCleanser/Models/PhotoLibrary.swift` – permission, scanning, grouping, deleting
- `StorageCleanser/Models/BackupManager.swift` – copy-and-verify to the chosen folder
- `StorageCleanser/Views/` – home screen, clean-up grid, backup guide
