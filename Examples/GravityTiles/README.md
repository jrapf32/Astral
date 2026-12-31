# Gravity Tiles

This standalone Objective-C demo draws 16 mock tiles using UIKit and SF Symbols. It runs entirely inside its own view controller. The controls are decorative and do not change device settings.

## Run in a sample app

1. Create an iOS UIKit app in Xcode with Objective-C, ARC and an iOS 15 or newer deployment target.
2. Add both GravityTilesViewController files to the app target.
3. In the main storyboard, select the initial view controller and set its custom class to `GravityTilesViewController`.
4. Run in the simulator or on a device.

## Try it

- Tap **Drop** to start the simulation. Tap it again to replay.
- Drag **Tilt** while the tiles are moving to change the direction of gravity. The slider works without motion sensors.
- Tap **Reset** to restore the grid. The tilt angle is preserved. Resizing the view also restores the grid.

The circular buttons have elliptical collision bounds. The media panel, connectivity panel and level controls use rectangular bounds. Each panel moves as one piece. The simulation uses UIKit Dynamics and has no dependency on Astral.
