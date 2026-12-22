<p align="center"><img src="icona.png" width="128" alt="Icona DataLeash"></p>

# DataLeash

App per la barra dei menu di macOS che tiene al guinzaglio il traffico dati quando sei in hotspot o su una rete a consumo: scegli quali app possono usare internet, guarda quanto consuma ciascuna e quanti GB hai usato con ogni operatore.

- **Accensione con un clic**: quando DataLeash è accesa, solo le app consentite possono andare in rete; le altre restano bloccate.
- **Consumi per app**, in tempo reale, separati tra rete a consumo e rete normale.
- **Consentite per un po'**: 15 minuti o 1 ora, anche direttamente dalla notifica di un'app bloccata.
- **Profili** con insiemi di app consentite diverse e **automazioni**: accensione automatica su hotspot o reti a consumo, in modalità dati ridotti o su reti Wi-Fi scelte.
- **Operatori**: riconosce l'operatore (fibra di casa, SIM del telefono in hotspot…) e somma i consumi di ciascuno, con limite di GB e giorno di rinnovo facoltativi e avvisi all'80% e al 100%.
- **Statistiche** giornaliere, settimanali e mensili, esportabili in CSV.
- **Rete di casa**: i dispositivi collegati alla rete locale con tempo di risposta, avviso facoltativo per quelli nuovi e, con i router compatibili (FRITZ!Box), la velocità totale della casa. Mai su hotspot o reti a consumo.
- **Aggiornamenti automatici** dalle Release di GitHub: DataLeash si aggiorna da sola quando le sue finestre sono chiuse e non sei su una rete a consumo (si può disattivare nelle Impostazioni).

## Installazione

1. Scarica [**DataLeash.zip**](https://github.com/alecensi82/DataLeash/releases/latest/download/DataLeash.zip) (sempre l'ultima versione) oppure vai alla pagina [Releases](https://github.com/alecensi82/DataLeash/releases/latest).
2. Estrai lo zip e trascina **DataLeash.app** in **Applicazioni** (il filtro di rete funziona solo da lì).
3. Aprila e segui la configurazione iniziale: macOS chiede di consentire l'estensione di sistema (Impostazioni di Sistema → Generali → Login ed estensioni) e il filtro dei contenuti di rete.

Requisiti: macOS 13 Ventura o successivo.

## Come funziona

DataLeash usa un filtro dei contenuti di rete (`NEFilterDataProvider`) installato come estensione di sistema. Il filtro riconosce l'app che apre ogni connessione dalla sua firma, applica le regole e conta i byte trasferiti; l'app nella barra dei menu raccoglie i conteggi via XPC e li salva in `~/Library/Application Support/DataLeash`. Le reti locali non vengono filtrate.

L'operatore viene riconosciuto dall'ASN dell'indirizzo IP pubblico, con una richiesta fatta direttamente sull'interfaccia fisica (quindi anche con una VPN attiva). Si può disattivare nelle Impostazioni.

## Compilare dal codice

Servono Xcode 16+ e un account Apple Developer con l'autorizzazione Network Extension.

```bash
./build.sh                    # compila, installa in /Applications e riavvia (uso locale)
Scripts/release.sh --publish  # Developer ID + notarizzazione + release GitHub
```

La versione si cambia in `DataLeash.xcodeproj` (`MARKETING_VERSION`). Team di firma e prefisso dei bundle sono in `Config.xcconfig`: se compili con un altro account cambia `DEVELOPMENT_TEAM` e `BUNDLE_ID_PREFIX` (e `Updater.teamID`/`Updater.repo` in `Sources/App/Services/Updater.swift`).

## Struttura

```
Sources/
  App/        app per la barra dei menu e finestra principale, aggiornamenti
  Extension/  filtro di rete (estensione di sistema)
  Shared/     modelli e protocollo XPC condivisi
Resources/    icona (Assets.xcassets), Info.plist, entitlements
Scripts/      release.sh (firma, notarizzazione, pubblicazione), make-icon.swift
build.sh      build locale
icona.png     icona 1024 px
```

In locale, non nel repository: `Release/` (zip notarizzati di ogni versione), `Backup/` (sorgenti di ogni versione) e `Proposte/` (bozze di icone).

## Licenza

MIT
