# Verseway

**How many songs until you get home?** Verseway puts your music on the road. Track lengths divide the route into coloured sections, album covers mark the music ahead, and skipping a song changes what comes next.

<p align="center">
  <img src="Docs/Route.png" width="32%" alt="The four-song route home and the five-song river route">
  <img src="Docs/Turn.gif" width="32%" alt="The turn banner turns red at the chorus as the car crosses the bridge">
  <img src="Docs/Player.png" width="32%" alt="The blue player, its upcoming songs and the option to take a longer route">
</p>

Verseway is an independent SwiftUI prototype for iPhone and iPad on iOS or iPadOS 17 or later. It was inspired by [Tatiana Digital’s concept](https://www.instagram.com/reel/DhgNvzExyhy/).

[Download the simulator walkthrough](https://github.com/Raph7932/Verseway/releases/download/v1.0-beta.1/Verseway-Preview.mp4) · [All downloads](https://github.com/Raph7932/Verseway/releases/tag/v1.0-beta.1)

## Try it

| Device | Download | Open |
| --- | --- | --- |
| iPad running iPadOS 18+ | [iPad project](https://github.com/Raph7932/Verseway/releases/download/v1.0-beta.1/Verseway-iPad.zip) | Unzip in Files, open **Verseway.swiftpm** in [Swift Playground](https://apps.apple.com/au/app/swift-playground/id908519492), then tap **Run App**. |
| iPhone or iPad | [Unsigned IPA](https://github.com/Raph7932/Verseway/releases/download/v1.0-beta.1/Verseway.ipa) | Sign the build using your own iOS installation workflow. Safari alone cannot install an unsigned IPA. |
| Mac with Xcode | [Xcode project](https://github.com/Raph7932/Verseway/releases/download/v1.0-beta.1/Verseway-Xcode.zip) | Unzip, open **Verseway.xcodeproj**, select an iOS simulator and press **Run**. Select your team and a unique bundle identifier for a physical device. |

The app itself targets iOS and iPadOS 17. The [current Swift Playground download](https://apps.apple.com/au/app/swift-playground/id908519492) requires iPadOS 18 or later. See Apple’s guides to [running an app on iPad](https://support.apple.com/en-au/guide/playgrounds-ipad/itc650868b1f/ipados) and [running a project in Xcode](https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices).

## A drive in 78 seconds

1. Start on the illustrated London route. **4 songs** goes straight home. **5 songs** takes two extra simulated minutes along the river.
2. Tap a cover or white dot to check where a song finishes. The map button in the directions card also lists the track changes.
3. Tap **GO** beside 4 songs. Leave the first song running. Its chorus lines up with the first turn. The floating speaker toggles voice guidance.
4. Skip a track. Pan the map, try **Re-centre**, then tap the cover to open the large player. Choose **One more song** or **Take the long way** before the river turn. The extra track count depends on your queue.
5. When you arrive, let the track finish or stop the music. Tap the music note, then tap a coloured street or open the list to replay a memory.

The demo is offline and asks for no permissions. The map is fictional. Its short, original instrumentals run at normal audio speed while the route and music clocks advance ten times faster. Selecting personal music uses real time. The speed and limit in the London demo are illustrative.

<p align="center">
  <img src="Docs/iPad.png" width="100%" alt="The London drive on iPad in landscape, with the directions at the side of the map">
</p>

## Preview your own route without GPS

Tap **London demo** at the top and scroll down to **Preview Sydney Opera House** for a route from Sydney Town Hall. For a different route, select **Change** beside **From**, search for a starting point, then choose a destination. Tap **Play** on a route to follow it with your music. These previews use online Apple Maps directions and skip personal street history.

## Your music and places

- Tap **Change** beside **Music for the drive**, then **Choose library music** for songs and playlists or **Import from Files** for your own audio. Library playback uses Apple’s [app-specific music player](https://developer.apple.com/documentation/mediaplayer/mpmusicplayercontroller/applicationmusicplayer). Music availability can depend on the device, downloaded content, account and subscription. Queues cycle so there is music to cover the trip.
- **Mark chorus here** in the player menu saves the current playback position. A turn can display the cue when a marked chorus and its estimated time coincide. A mark never changes a live turn or delays its spoken instruction.
- To use GPS, choose **My location** as the start, search for a destination and tap **Get routes from my location**. Save the destination with the bookmark button. Distances default to kilometres for real trips and miles for the London demo.
- **My streets** keeps sample memories separate from real trips. To keep your own listening history, open the destination picker, scroll to **Settings** and enable **Remember my streets**. Tap the music note and select the street list, then switch to **My trips** to see it. You can forget individual entries or clear the map.

<details>
<summary>See the detour, arrival and street replay on iPhone</summary>

<p align="center">
  <img src="Docs/Detour.png" width="32%" alt="Overview of the longer route beside the river">
  <img src="Docs/Arrival.png" width="32%" alt="Arrival with a choice to stay until the music finishes">
  <img src="Docs/Replay.png" width="32%" alt="King’s Road selected on the listening map, with a replay button">
</p>
</details>

## Scope

Plan while parked. Verseway is an experimental music companion. Use a dedicated navigation app for driving. Open the trip details to hand a real destination to Apple Maps. Switching apps pauses Verseway.

Live trips need a connection, a recent accurate GPS fix and a device with suitable location hardware. [MapKit](https://developer.apple.com/documentation/mapkit/mkdirections) supplies the route and total ETA. Verseway estimates song boundaries by distance along each step. It offers an alternate route only when Maps returns a suitable choice. It flags loss of position or a departure from the route and allows manual recalculation. It does not supply live speed limits, automatic traffic updates, background navigation or CarPlay.

## Privacy

Verseway has no account, backend, advertising or analytics. Apple services process searches, routing, street-name lookups and Music playback as needed. The app asks for location only for a real trip or a nearby search and asks for music access only when you choose library music. It has no always-on location permission.

Real street history starts off. Enabling it saves music details, local times and short position samples inside the app on this device. It stores up to 300 street and song pairs, with one recent trace per pair. Street naming is best effort and can have gaps. Turning recording off stops future saves. Use **Clear my street history** to remove existing entries. Saved destinations, song favourites and copied audio are stored separately. Remove imported audio by swiping its row. Verseway keeps the originals in Files intact.

## Verification

The [beta build](https://github.com/Raph7932/Verseway/actions/runs/52457053429) passed 23 core tests and 12 interface tests on Simulator with iOS and iPadOS 26.2. Eight ran on iPhone 17 Pro, including a complete four-song drive without time jumps. Four ran on an 11-inch iPad Pro. The unsigned arm64 device build targets both iPhone and iPad.

The [iPad project check](https://github.com/Raph7932/Verseway/actions/runs/52456934944) compiled the unzipped Swift Playground app in Xcode for iOS and Simulator. Both that check and the [iPhone walkthrough](https://github.com/Raph7932/Verseway/actions/runs/52456182907) verified importing, playing and removing a local recording. They exercised six location states using test coordinates and requested Apple Maps routes between Sydney Town Hall and the Opera House without requesting location access.

The video uses a scripted iPhone Simulator run. It includes tap indicators, edited timing, a jump to arrival and music mixed from the app’s own recordings. Physical installation, GPS reception and playback with a personal Music account still need testing on a device.

## Development

The app has no third-party runtime dependencies. The included Xcode project builds directly. The root Swift package contains the portable route, queue and street-history engine.

```sh
swift test
python3 Scripts/package.py
python3 Scripts/verify_ipa.py output/Verseway.ipa
```

The manual GitHub workflow builds the unsigned arm64 app, exercises Simulator and can independently compile the Swift Playgrounds package. Signing keys and provisioning profiles are never needed by the workflow. After running the device build, use the verification script to inspect the IPA before signing.

## Credits

The cover art, app icon, vehicle sprite and five short instrumental recordings were created for this prototype using OpenAI image and Sound tools. Demo tracks use fictional artist credits. No audio, footage or screenshots from the reference Reel are included. Apple, Apple Maps, Apple Music, Swift Playground and Xcode are trademarks of Apple Inc.
