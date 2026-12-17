# Launch Control voor Windows

[LaunchControl-Setup-2026.12.17.2.exe](https://github.com/kasparbreetvelt-design/Launch-Control/raw/refs/heads/main/installer/LaunchControl-Setup-2026.12.17.2.exe)

Setup 2026.12.17.2 haalt Dashboard met Gmail-teller na GitHub-aanmelding uit de privécatalogus. De vorige openbare setup 2026.12.16.4 blijft in de map installer. Laad de uitgepakte extensie via chrome://extensions in ontwikkelaarsmodus.

De Nederlandstalige setup bevat Launch Control 2026.12.10.1 (test). Het bestand is niet digitaal ondertekend.

De Fotoverkleiner, de ZIP-uitpakker en de Caps Lock-helper zijn optioneel en werken zonder GitHub-account. Kies voor de ZIP-uitpakker een lege map. Terwijl Launch Control draait komen uitgepakte bestanden in Uitgepakt en de oorspronkelijke ZIP-bestanden in ZIP-archief. De Caps Lock-helper schakelt Caps Lock uit na tien seconden inactiviteit terwijl Launch Control draait. Een actieve Multitool blijft behouden. Dashboard vereist toegang tot de privécatalogus.

Sluit Launch Control ook via het systeemvak. Kies na het openbare aanbod voor lokale opties of meld je aan bij GitHub voor extra pakketten. De toegang hangt af van je rechten. Vink alleen de gewenste acties aan. Setup installeert of herstelt de basis en voert daarna de gekozen acties uit.

De controle gebruikt Launch Control-instellingen, bekende startbestanden en beschikbare pakketversies. Onbekend betekent dat de versie niet kon worden vergeleken. Loskoppelen behoudt bestanden. Beheerde pakketten kunnen na bevestiging naar de Prullenbak. Externe programma's verwijder je via Windows en extensies via Chrome.

## Zelf bouwen

Voer in installer eerst Build.ps1 uit met Windows PowerShell 5.1 en compileer daarna Setup.iss met Inno Setup 6.7.3. De gegenereerde Appbeheer.ps1 bevat de modulefuncties uit de meegeleverde versie. Gebruik de parameters Check en PrivateCheck om de lokale lijst en een gesimuleerde privélijst te testen.

## Eerdere scriptinstallatie
# Launch Control – public test build 2026.12.08.2

Clean Windows launcher prototype. Requires Windows PowerShell 5.1 and Windows Forms.
Install.ps1 creates a separate test shortcut. Start.ps1 checks a fixed GitHub source on launch. Local configuration is stored in LocalAppData\LaunchControl and never published. All modules start disabled. Choose a trusted local installer or existing application/service/extension. Chrome extensions must be loaded manually in Chrome, and browser registration is not verified. GitHub and ChatGPT links are configured locally; no accounts or credentials are bundled. App exit and browser session are not force-terminated when disabled. This is not a full migration of the existing workplace version. Public code contains no workplace dashboard, printer drivers, internal documents, or personal account links.
Update integrity: HTTPS, fixed repository, SHA-256, monotonic version, self-test and fallback; not a cryptographic signature. No stable release yet. Do not publish local config.

## Local source change archive
Before a version update, Start.ps1 snapshots the outgoing LaunchControl.ps1 and compares it against its historical version in this repository. Only the zero-context Git diff and version/hash metadata are queued; settings, logs and other applications are excluded. Git is required for comparison. Automatic upload requires a local, explicitly opted-in `change-archive.json` in `%LOCALAPPDATA%/LaunchControl`, containing `{"enabled":true,"repository":"owner/private-repository"}`, and GitHub CLI authentication with write access to that private repository. The launcher checks repository privacy before sending. Potentially sensitive patches are kept locally; the filter is not a guarantee of secret detection. No upload to the public launcher repository. The queue is retried on normal startup, one item per startup. Existing installations must receive the new Start.ps1 via the installer or a local launcher update. `Start.ps1 -ArchiveSelfTest` checks the diff and privacy guard without sending data.


New change records (schema 2) include the computer name, registration timestamp with timezone, and the optional explicitly configured profile name. The timestamp is the capture time, not the historical edit time, and the profile name is not verified authorship. `Start.ps1 -ArchiveProfile` allows the employee to enter the same name or initials as used for quick texts. Existing schema 1 records remain supported; no retroactive name attribution. The Excel register is separate; automatic import is not yet installed.


## Medewerker / Beheer (2026.12.09.7)
The normal role is employee. The Beheer tab is exposed only when GitHub CLI confirms the authorized account and admin permissions on the separate private administration repository; access is checked again for privileged actions. The entered employee name never grants access. GitHub enforces repository access independently of the launcher; use the administration account only in its own protected Windows session, not on a shared employee account. The separate private archive is not the employee app catalog. Employees can create local suggestions and source change reports without repository write access. The administrator must collect these local reports or use a future authorized submission service; direct employee uploads are disabled. The admin archive is accessible only according to actual GitHub permissions. No automatic publication or Excel import is included yet.




