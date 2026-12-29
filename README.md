# Verseway

A SwiftUI music map for iPhone and iPad, inspired by Tatiana Digital’s Maps and Music concept.

Verseway divides a route by the duration of the music in your queue. The built-in London drive uses original instrumental clips and a fictional map. Its clock runs at ten times normal speed. The real trip companion uses MapKit and your device’s music library or audio files.

## Development

The route geometry, playback projection and street history models are a standalone package. Run `swift test` on a Mac to exercise them. The manually triggered build uses a standard public macOS runner. The project contains no signing keys.

This is an experimental companion. Plan while parked and use a dedicated navigation app for driving directions.
