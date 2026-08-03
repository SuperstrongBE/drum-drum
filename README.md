# DrumDrum

Prototype iOS (SwiftUI) de l'issue [#1](https://github.com/SuperstrongBE/drum-drum/issues/1) :
machine à 8 pads, enregistrement micro par pad, bibliothèque pour réassigner
les sons enregistrés.

## Lancer

```sh
xcodegen generate          # si DrumDrum.xcodeproj n'existe pas encore
open DrumDrum.xcodeproj    # puis ⌘R sur un simulateur ou un iPhone
```

Le projet est décrit dans `project.yml` (xcodegen) — le `.xcodeproj` est généré.

## Utilisation

- **Jouer** : taper les pads (multitouch, déclenchement au toucher, pas au relâchement).
- **Enregistrer** : `REC` → taper un pad → parler/jouer → retaper le même pad pour arrêter.
  Le son est sauvegardé et assigné au pad.
- **Bibliothèque** : préécoute, réassignation de n'importe quel enregistrement à
  n'importe quel pad, suppression, retour au son par défaut.

Un kit de 8 sons par défaut (kick, snare, hats, clap, toms, cowbell) est
synthétisé en mémoire au lancement — aucun asset embarqué.

## Latence tap → son

C'est le point central du prototype (`AudioEngine.swift`, `PadGridView.swift`) :

1. **Déclenchement au touch-down** via une `UIView` UIKit (`touchesBegan`)
   posée sur la grille — un `Button` SwiftUI ne déclenche qu'au relâchement,
   et UIKit donne le multitouch (kick + hat simultanés).
2. **Aucun travail au moment du tap** : les sons sont des `AVAudioPCMBuffer`
   décodés en RAM et convertis au format canonique (48 kHz stéréo) à
   l'assignation, jamais à la lecture.
3. **Lecteurs toujours prêts** : un `AVAudioPlayerNode` par pad, attaché au
   moteur et déjà en `play()`. Le tap ne fait qu'un
   `scheduleBuffer(at: nil, options: .interrupts)`, qui part au prochain
   cycle E/S et coupe la lecture en cours (retrigger instantané).
4. **Buffers matériels courts** : `setPreferredIOBufferDuration(0.005)`
   (~5 ms demandés ; 2,7 ms obtenus en simulateur). La latence réelle mesurée
   par la session est affichée dans l'en-tête de l'app.
5. Dans `DrumMachine.padDown`, `audio.trigger()` est appelé **avant** toute
   mutation `@Published`, pour que le son parte avant l'invalidation SwiftUI.
