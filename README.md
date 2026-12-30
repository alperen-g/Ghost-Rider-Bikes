# Ghost Rider · 1.0.5

**GTA VI Story Mode • Windows • VISE Luau**

Ignite both wheels, leave a short trail of fire through turns and launch into a directional air boost. Hop, ride wheelies and lift the rear wheel (stoppies) even with Fire Mode off, including the Avarus. Hold the jump button to charge a higher leap, or tap it on a wheelie to bounce on the rear tire.

**Original mod credit** · Based on [Vice Wheelie 1.5.2 by Claus](https://github.com/Claus-GS/ViceWheelie). This independent VISE adaptation builds on its bunny hop and vehicle list. The original MIT notice is included in [LICENSE.txt](LICENSE.txt).

[Installation](#installation) · [Controls](#controls)

## Installation

1. Close the game. Use a working [VISE installation](https://github.com/letilav0/VISE/releases) with Luau scripting enabled; keyboard or controller supported. Ghost Rider runs independently of the original Vice Wheelie package.
2. **Upgrading from an earlier Ghost Rider release?** Overwrite its two existing Ghost Rider files with the new ones. **Upgrading from V13 or earlier?** Move `vice_wheelie_hop_vise.luau` out of the active scripts folder. Disable any other running copy of Vice Wheelie to avoid duplicate impulses. The old sounds `wheel_soft_v11.wav` and `wheel_ignite.wav` are no longer needed by this mod.
3. Copy **both files** from the ZIP’s `scripts` folder into the game's existing VISE `scripts` folder. The layout should look like this.

```text
<game folder>/
└── scripts/
    ├── ghost_rider.luau
    └── ghost_rider_ignite.wav
```

4. Start Story Mode, get on a motorcycle as the driver and try a normal hop. To enable Fire Mode, hold both triggers or W + S (default throttle and brake keys) for two seconds. Look for the ignition flash and burning tires. Each ride starts with Fire Mode off.

## Controls

**PlayStation**
- Toggle Fire Mode: Hold R2 + L2 for 2 seconds.
- Hop / charged jump: Tap Circle, or hold and release.
- Wheelie (front wheel lift): While moving forward, pull the left stick down.
- Front-wheel ride (rear wheel lift): While moving forward, push the left stick up. Hold the throttle to keep rolling on the front wheel; no brake is required. Braking with the stick up also works for a normal stoppie.
- Ground or air boost (Fire Mode only): Click and hold L3.
- Avarus backflip assist (Fire Mode): Pull the left stick back in midair.

**Xbox**
- Toggle Fire Mode: Hold RT + LT for 2 seconds.
- Hop / charged jump: Tap B, or hold and release.
- Wheelie (front wheel lift): While moving forward, pull the left stick down.
- Front-wheel ride (rear wheel lift): While moving forward, push the left stick up. Hold the throttle to keep rolling on the front wheel; no brake is required. Braking with the stick up also works for a normal stoppie.
- Ground or air boost (Fire Mode only): Click and hold LS.
- Avarus backflip assist (Fire Mode): Pull the left stick back in midair.

**Keyboard**
- Toggle Fire Mode: Hold W + S for 2 seconds.
- Hop / charged jump: Tap B, or hold and release.
- Ground or air boost (Fire Mode only): Hold X.
- Avarus backflip assist (Fire Mode): Hold S in midair.
- Wheelie: While moving forward, hold W + I.
- Front-wheel ride: While moving forward, hold W + K.
- Braking stoppie: Hold S + K or the previous S + I shortcut.

With default keyboard bindings, hold throttle and brake together to perform a burnout and ignite the wheels. Release the activation buttons before toggling again. Dismounting turns Fire Mode off.

- Fire Mode OFF: A full 0.55-second charge targets 2 m on motorcycles (twice the original Vice Wheelie 1 m bicycle hop target). Normal bicycle hops target up to 1 m.
- Fire Mode ON: A full 1.25-second charge still targets 15 m on motorcycles. Actual height depends on bike physics and terrain. Tap just before the rear wheel lands to chain wheelie hops in either mode.
- Wheelie and stoppie assistance work in both modes on classified motorcycles, with extra pitch torque for the Avarus. The assistance acts only while rolling forward with ground or near-ground wheel contact. Push the stick forward to lift and balance the rear wheel without braking; gas provides mild supplementary horizontal drive while the rear is raised, capped at 16 m/s for the extra drive (not a vehicle speed limiter). Release the stick (or I/K) to stop the extra torque and drive. Holding both pedals remains reserved for Fire Mode. The assist does not lock the rider, impose an orientation, or change airborne pitch controls. The exact lift angle depends on bike physics and road contact.
- Boost lasts up to 0.65 s per press. Release and press again to repeat. Point the nose upward for lift in the air. The mod suppresses the horn while boosting.
- The flame trail follows the rear tire on the ground and fades within about 2.6 s. At speed the oldest flames clear sooner. The script uses visual particles and adds temporary protection during high falls. Crashes can still cause damage.
- The Avarus assist adds a brief nudge if backward rotation stalls. Steering and landing remain under player control.

- The rider gradually sweats while Fire Mode is active; sweat fades naturally after deactivation.

## Troubleshooting and removal

**No ignition** — Check for a nested `scripts/scripts` folder, confirm Luau is enabled and check the VISE log for `[Ghost Rider 1.0.5]`. Try a Manchez as the driver.

**No sound** — Check the WAV filename and location above. Playback requires VISE audio support.

**Effects disappear** — If the game reports a real fire, the script stops its effects and attempts to extinguish the bike and rider. Once safe, switch Fire Mode off and on. Wheel positions and road height are approximate, especially on curbs.

**Uninstall** — Close the game and remove the two Ghost Rider files shown above. Leave other scripts in place.
