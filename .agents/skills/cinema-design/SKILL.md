---
name: cinema-design
description: Use when designing or reviewing Cinema iQ screens, motion, artwork, focus and input on Android, iOS or tvOS, or a web prototype for those experiences.
---

# Cinema iQ design review

Start with the requested flow, platform and input device. Inspect the existing screen, shared components and any approved screenshot. Work within the approved visual baseline unless the user requests a redesign. Select references from [Design references](references.md) for the issue at hand.

- **Artwork and hierarchy.** Choose a real title with a long original name and Arabic metadata. Inspect the screen with a portrait poster, a wide backdrop and missing art. Check the title and primary action against both light and dark imagery. Reserve consistent image and caption space for adjacent cards.
- **TV navigation.** Walk through the affected path one remote press at a time. Verify initial focus, the distinction between a focused row and a playing channel, and where Back and dismissal return focus. Check that informational text never traps the remote.
- **Phone and tablet.** Try the narrowest supported window, wide or split-screen layouts and rotation. Check the player, safe areas and target sizes with touch. For text entry, test Next, Done, dismissal and restored focus with the real input method when available.
- **Motion.** Identify what a transition communicates. For controls that appear from an icon, keep the origin aligned with the trigger in RTL. Check fast repeated presses, interrupted transitions and reduced motion. Confirm that playback and focus survive dismissal.
- **Stress cases.** Exercise a mixed Arabic/Latin title, large text, an empty library, an unavailable thumbnail and slow loading where relevant. Use temporary test fixtures in the platform's existing harness.
- **Verification.** Use Compose/Android instrumentation or XCTest on the affected native platform. Use browser testing for HTML prototypes. Report the device, steps and observed result. Distinguish a mockup, simulator screenshot, physical-device test and compile-only check.

Record a reusable design decision in existing project documentation when the user adopts it. Preserve the distinction between platform-specific choices such as touch gestures and TV remote navigation.
