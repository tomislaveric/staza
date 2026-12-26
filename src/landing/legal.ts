/** Imprint and the privacy policies of the website and of the app. German is the binding version. */
export type LegalPage = "imprint" | "privacy" | "appPrivacy";
type Locale = "en" | "de";

export const legalPages: LegalPage[] = ["imprint", "privacy", "appPrivacy"];

/** Addresses as seen by visitors. The pages link to each other and to the other language with them. */
export const legalPaths: Record<LegalPage, Record<Locale, string>> = {
  imprint: { en: "/imprint/", de: "/de/impressum/" },
  privacy: { en: "/privacy/", de: "/de/datenschutz/" },
  appPrivacy: { en: "/app-privacy/", de: "/de/app-datenschutz/" }
};

const address = `<address>
          Tomislav Eric<br />
          Teutschneureuter Str. 63b<br />
          76149 Karlsruhe<br />
          {{country}}
        </address>`;
const mail = '<a href="mailto:hello@staza.world">hello@staza.world</a>';
const at = (country: string): string => address.replace("{{country}}", country);

/** Objection and complaint: the same words in both policies. */
const rights: Record<Locale, string> = {
  de: `<p class="legal__notice"><strong>Widerspruchsrecht nach Art. 21 DSGVO:</strong> Soweit wir Daten auf Grundlage eines berechtigten Interesses verarbeiten, kannst du aus Gründen, die sich aus deiner besonderen Situation ergeben, jederzeit widersprechen.</p>
        <p>Du kannst dich außerdem bei einer Datenschutz-Aufsichtsbehörde beschweren. Für uns zuständig ist der <a href="https://www.baden-wuerttemberg.datenschutz.de/">Landesbeauftragte für den Datenschutz und die Informationsfreiheit Baden-Württemberg</a>, Heilbronner Straße 35, 70191 Stuttgart.</p>`,
  en: `<p class="legal__notice"><strong>Right to object under Art. 21 GDPR:</strong> where we process data on the basis of a legitimate interest, you can object at any time on grounds relating to your particular situation.</p>
        <p>You can also lodge a complaint with a data protection authority. The one responsible for us is the <a href="https://www.baden-wuerttemberg.datenschutz.de/">State Commissioner for Data Protection and Freedom of Information Baden-Württemberg</a>, Heilbronner Straße 35, 70191 Stuttgart, Germany.</p>`
};

const texts: Record<LegalPage, Record<Locale, { title: string; body: string }>> = {
  imprint: {
    de: {
      title: "Impressum",
      body: `
        <h2>Angaben gemäß § 5 DDG</h2>
        ${at("Deutschland")}

        <h2>Kontakt</h2>
        <p>E-Mail: ${mail}</p>

        <h2>Umsatzsteuer-ID</h2>
        <p>Umsatzsteuer-Identifikationsnummer gemäß § 27a Umsatzsteuergesetz: DE263207626</p>

        <h2>Kartendaten</h2>
        <p>Die Filme auf dieser Website zeigen Kartendaten von <a href="https://openfreemap.org">OpenFreeMap</a>, <a href="https://www.openmaptiles.org/">© OpenMapTiles</a> und <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>. Die Route darin ist erfunden.</p>`
    },
    en: {
      title: "Imprint",
      body: `
        <h2>Information according to § 5 DDG (German Digital Services Act)</h2>
        ${at("Germany")}

        <h2>Contact</h2>
        <p>Email: ${mail}</p>

        <h2>VAT ID</h2>
        <p>VAT identification number according to § 27a of the German VAT Act: DE263207626</p>

        <h2>Map data</h2>
        <p>The films on this website show map data from <a href="https://openfreemap.org">OpenFreeMap</a>, <a href="https://www.openmaptiles.org/">© OpenMapTiles</a> and <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>. The route in them is invented.</p>`
    }
  },
  privacy: {
    de: {
      title: "Datenschutz",
      body: `
        <p>Diese Erklärung gilt für die Website staza.world. Für die App gilt die <a href="/de/app-datenschutz/">Datenschutzerklärung der App</a>.</p>
        <p>Kurz gesagt: Diese Website setzt keine Cookies, speichert nichts auf deinem Gerät, misst nicht dein Verhalten und lädt nichts von anderen Anbietern. Verarbeitet wird nur, was technisch nötig ist, um dir die Seite zu zeigen, und was du uns selbst per E-Mail schickst.</p>

        <h2>Verantwortlicher</h2>
        ${at("Deutschland")}
        <p>E-Mail: ${mail}</p>

        <h2>Aufruf der Website</h2>
        <p>Wenn du die Website aufrufst, überträgt dein Browser Daten an den Webserver: IP-Adresse, Datum und Uhrzeit, die aufgerufene Datei, die übertragene Datenmenge, den Status der Anfrage, die zuvor besuchte Seite sowie Browser und Betriebssystem. Der Server kann diese Daten in Protokolldateien speichern.</p>
        <p><strong>Zweck:</strong> die Seite ausliefern, Fehler finden und Angriffe abwehren.</p>
        <p><strong>Rechtsgrundlage:</strong> Art. 6 Abs. 1 lit. f DSGVO. Das berechtigte Interesse ist der sichere und fehlerfreie Betrieb der Website.</p>
        <p><strong>Speicherdauer:</strong> Protokolldaten werden nach 45 Tagen gelöscht. Länger bleiben sie nur, wenn ein konkreter Angriff oder Missbrauch aufgeklärt werden muss.</p>
        <p>Ohne diese Daten kann die Website nicht angezeigt werden.</p>

        <h2>Hosting</h2>
        <p>Website und E-Mail-Postfach liegen bei ALL-INKL.COM – Neue Medien Münnich, Inhaber René Münnich, Hauptstraße 68, 02742 Friedersdorf, Deutschland. Der Anbieter verarbeitet die hier genannten Daten in unserem Auftrag.</p>

        <h2>Kontakt per E-Mail</h2>
        <p>Wenn du uns schreibst, verarbeiten wir deine E-Mail-Adresse und den Inhalt deiner Nachricht, um dir zu antworten.</p>
        <p><strong>Rechtsgrundlage:</strong> Art. 6 Abs. 1 lit. f DSGVO. Das berechtigte Interesse ist die Beantwortung deiner Anfrage. Geht es um einen Vertrag, gilt Art. 6 Abs. 1 lit. b DSGVO.</p>
        <p><strong>Speicherdauer:</strong> bis dein Anliegen erledigt ist, sofern keine gesetzlichen Aufbewahrungspflichten bestehen.</p>

        <h2>Links zu anderen Websites</h2>
        <p>Links führen zum Beispiel zu OpenStreetMap. Erst wenn du einen Link anklickst, erhält der andere Anbieter Daten von dir. Dann gilt dessen Datenschutzerklärung.</p>

        <h2>Deine Rechte</h2>
        <p>Du hast das Recht auf Auskunft (Art. 15 DSGVO), Berichtigung (Art. 16), Löschung (Art. 17), Einschränkung der Verarbeitung (Art. 18) und Datenübertragbarkeit (Art. 20). Eine E-Mail an ${mail} genügt.</p>
        ${rights.de}
        <p>Automatisierte Entscheidungen oder Profiling gibt es nicht.</p>

        <p class="fine">Stand: 26. Dezember 2026</p>`
    },
    en: {
      title: "Privacy",
      body: `
        <p>This policy covers the website staza.world. The app has <a href="/app-privacy/">its own policy</a>. The <a href="/de/datenschutz/" hreflang="de">German version</a> is binding.</p>
        <p>In short: this website sets no cookies, stores nothing on your device, does not track you and loads nothing from other providers. We only process what is technically needed to show you the page, and what you send us by email.</p>

        <h2>Controller</h2>
        ${at("Germany")}
        <p>Email: ${mail}</p>

        <h2>Visiting the website</h2>
        <p>When you open the website, your browser sends data to the web server: IP address, date and time, the requested file, the amount of data transferred, the status of the request, the page you came from, and your browser and operating system. The server may store this data in log files.</p>
        <p><strong>Purpose:</strong> delivering the page, finding errors and fending off attacks.</p>
        <p><strong>Legal basis:</strong> Art. 6(1)(f) GDPR. The legitimate interest is running the website securely and without errors.</p>
        <p><strong>Retention:</strong> log data is deleted after 45 days. It is kept longer only if a specific attack or misuse has to be investigated.</p>
        <p>The website cannot be shown without this data.</p>

        <h2>Hosting</h2>
        <p>The website and the mailbox are hosted by ALL-INKL.COM – Neue Medien Münnich, owner René Münnich, Hauptstraße 68, 02742 Friedersdorf, Germany. The provider processes the data named here on our behalf.</p>

        <h2>Contact by email</h2>
        <p>If you write to us, we process your email address and the content of your message in order to reply.</p>
        <p><strong>Legal basis:</strong> Art. 6(1)(f) GDPR. The legitimate interest is answering your request. If it concerns a contract, Art. 6(1)(b) GDPR applies.</p>
        <p><strong>Retention:</strong> until your request is settled, unless the law requires us to keep it.</p>

        <h2>Links to other websites</h2>
        <p>Links lead to OpenStreetMap, for example. The other provider receives data from you only when you follow a link. Its own privacy policy then applies.</p>

        <h2>Your rights</h2>
        <p>You have the right of access (Art. 15 GDPR), rectification (Art. 16), erasure (Art. 17), restriction of processing (Art. 18) and data portability (Art. 20). An email to ${mail} is enough.</p>
        ${rights.en}
        <p>There is no automated decision-making or profiling.</p>

        <p class="fine">Last updated: 26 December 2026</p>`
    }
  },
  appPrivacy: {
    de: {
      title: "Datenschutz der App",
      body: `
        <p>Diese Erklärung gilt für die Staza-App und den Server, mit dem sie arbeitet. Für die Website gilt eine <a href="/de/datenschutz/">eigene Erklärung</a>.</p>
        <p>Kurz gesagt: Staza macht aus deinen Aktivitäten Videos und eine leuchtende Karte. Dafür speichern wir deine E-Mail-Adresse und deine Strecken. Nur du siehst sie in der App, bis du selbst etwas teilst. Es gibt keine Werbung und keine Analyse deines Verhaltens, und wir verkaufen keine Daten.</p>

        <h2>Verantwortlicher</h2>
        ${at("Deutschland")}
        <p>E-Mail: ${mail}</p>

        <h2>Konto und Anmeldung</h2>
        <p>Für dein Konto speichern wir deine E-Mail-Adresse und einen Anzeigenamen. Er entsteht aus dem Teil der Adresse vor dem @. Zur Anmeldung schicken wir dir einen Code, der 10 Minuten gilt. Gespeichert wird davon nur ein Prüfwert.</p>
        <p>Legst du einen Passkey an, speichern wir seinen öffentlichen Schlüssel, seine Kennung, technische Angaben zum Passkey und wann er zuletzt benutzt wurde. Gesicht, Fingerabdruck und privater Schlüssel erreichen uns nie.</p>
        <p>Zu jeder Anmeldung speichern wir Beginn, letzte Nutzung und Ablauf. Sie endet spätestens nach 30 Tagen. Außerdem halten wir Sicherheitsereignisse mit Zeitpunkt fest, zum Beispiel eine Anmeldung oder einen neuen Passkey. Damit niemand Codes ausprobiert, zählen wir die Anfragen je E-Mail-Adresse und kurzzeitig je IP-Adresse.</p>
        <p><strong>Zweck:</strong> dein Konto bereitstellen und vor Missbrauch schützen.</p>
        <p><strong>Rechtsgrundlage:</strong> Art. 6 Abs. 1 lit. b DSGVO (Nutzungsvertrag) für Konto und Anmeldung, Art. 6 Abs. 1 lit. f DSGVO für den Schutz vor Missbrauch. Das berechtigte Interesse ist die Sicherheit der Konten.</p>
        <p>Ohne E-Mail-Adresse kannst du die App nicht nutzen.</p>

        <h2>Aktivitäten und Strecken</h2>
        <p>Wenn du eine FIT- oder GPX-Datei auswählst, überträgt die App sie an unseren Server. Der Server liest sie aus und löscht sie danach. Gespeichert werden Sportart, Titel und Beschreibung aus der Datei, Beginn, Dauer, Distanz, Höhenmeter und die Strecke mit Position, Uhrzeit und Höhe jedes Punktes. Andere Werte in der Datei, zum Beispiel deine Herzfrequenz, speichern wir nicht.</p>
        <p>Daraus berechnet der Server deine Höhepunkte, etwa deinen längsten Anstieg, und die Pässe, Burgen, Gipfel und anderen Orte, die du besucht hast. Er erkennt auch, ob du dieselbe Aktivität schon importiert hast. Wir speichern außerdem deinen gewählten Lichtstil und ob du eine Aktivität schon angesehen hast.</p>
        <p class="legal__notice"><strong>Gut zu wissen:</strong> Strecken können verraten, wo du wohnst und wann du unterwegs bist. Andere Nutzer sehen sie in Staza nicht. Ein Video, das du teilst, zeigt aber deine Strecke und ihre Umgebung.</p>
        <p><strong>Zweck:</strong> Videos, Höhepunkte, besuchte Orte und deine Karte.</p>
        <p><strong>Rechtsgrundlage:</strong> Art. 6 Abs. 1 lit. b DSGVO.</p>

        <h2>Import von Garmin (geplant)</h2>
        <p>Eine Verbindung mit Garmin Connect ist geplant und noch nicht verfügbar. Zurzeit erhalten wir darüber keine Daten von Nutzern.</p>
        <p>Geplant ist: Du verbindest dein Garmin-Konto selbst und kannst die Verbindung jederzeit trennen. Garmin schickt uns dann neue Aktivitäten, und wir verwenden sie für dieselben Zwecke wie eine Datei, die du selbst auswählst. Gesundheitsdaten wie Schlaf oder Stress fragen wir nicht an. Bevor die Verbindung startet, ergänzen wir hier die Einzelheiten.</p>

        <h2>Mitteilungen</h2>
        <p>Wenn du Mitteilungen erlaubst, speichern wir die Gerätekennung für Mitteilungen, die Apple vergibt, die Version der App und die Sprache. Eine Mitteilung sagt dir, dass das Video einer automatisch eingetroffenen Aktivität fertig ist. Sie läuft über Apple und kann Distanz und Höhepunkt enthalten, aber keine Ortsnamen.</p>
        <p><strong>Rechtsgrundlage:</strong> deine Einwilligung, Art. 6 Abs. 1 lit. a DSGVO. Du kannst sie jederzeit in den Einstellungen deines iPhones widerrufen. Was bis dahin geschah, bleibt rechtmäßig. Nach dem Abmelden schicken wir nichts mehr an das Gerät.</p>

        <h2>Karten</h2>
        <p>Für Karte und Videos lädt dein iPhone Kartenausschnitte direkt von OpenFreeMap. Der Anbieter erhält dabei deine IP-Adresse, den Zeitpunkt, technische Angaben zur App und die abgerufenen Ausschnitte. Sie zeigen die Gegend, die du ansiehst, also meist die Umgebung deiner Strecken. Deine Strecke selbst, deinen Namen und deine E-Mail-Adresse erhält er nicht.</p>
        <p>Betreiber ist Hyperknot Software Kft., Petofi Sandor utca 48, 2724 Ujlengyel, Ungarn, in eigener Verantwortung. Ausgeliefert werden die Karten über Cloudflare. Nach Angaben des Betreibers enthalten seine Zugriffsprotokolle keine IP-Adressen, Fehlerprotokolle können sie enthalten, und beide werden nach 7 Tagen gelöscht. Mehr steht in der <a href="https://openfreemap.org/privacy/">Datenschutzerklärung von OpenFreeMap</a>.</p>
        <p><strong>Rechtsgrundlage:</strong> Art. 6 Abs. 1 lit. b DSGVO. Ohne Kartendaten gibt es weder Karte noch Video.</p>

        <h2>Was auf deinem iPhone bleibt</h2>
        <p>Videos entstehen auf deinem Gerät. Wir erhalten sie nicht. Teilst du ein Video, entscheidest du, wer es bekommt.</p>
        <p>Die App speichert auf dem Gerät deine Anmeldung im Schlüsselbund, Vorschaubilder deiner Strecken und geladene Kartenausschnitte. Beim Abmelden löscht sie Anmeldung und Vorschaubilder. Kartenausschnitte können im Zwischenspeicher bleiben, bis iOS ihn leert oder du die App entfernst. Diese Speicherung ist nötig, damit die App funktioniert (§ 25 Abs. 2 Nr. 2 TDDDG).</p>
        <p>Den aktuellen Standort deines iPhones fragt die App nicht ab.</p>

        <h2>Betrieb des Servers</h2>
        <p>Bei jeder Anfrage der App verarbeitet der Server deine IP-Adresse, um zu antworten. Tritt ein Fehler auf, schreibt er eine technische Meldung in ein Protokoll. Sie kann sich im Einzelfall auf dich beziehen und bleibt nur so lange, wie wir sie für die Fehlersuche brauchen.</p>
        <p><strong>Rechtsgrundlage:</strong> Art. 6 Abs. 1 lit. f DSGVO. Das berechtigte Interesse ist ein sicherer und fehlerfreier Betrieb.</p>

        <h2>Wer Daten erhält</h2>
        <p>In unserem Auftrag und nach unseren Weisungen arbeiten:</p>
        <ul>
          <li><strong>Contabo GmbH</strong>, Welfenstraße 22, 81541 München: Server und Datenbank der App. Unterauftragnehmer für den Betrieb des Rechenzentrums ist Contabo France SAS, 2 rue Taunus, 67630 Lauterbourg, Frankreich.</li>
          <li><strong>ALL-INKL.COM – Neue Medien Münnich</strong>, Inhaber René Münnich, Hauptstraße 68, 02742 Friedersdorf: Versand der Anmeldecodes und unser E-Mail-Postfach.</li>
        </ul>
        <p>In eigener Verantwortung erhalten Daten, soweit oben beschrieben:</p>
        <ul>
          <li><strong>OpenFreeMap</strong> (Hyperknot Software Kft., Ungarn), wenn dein iPhone Karten lädt.</li>
          <li><strong>Apple</strong>, wenn du Mitteilungen erlaubst. Für den App Store ist Apple selbst verantwortlich. Es gilt die <a href="https://www.apple.com/de/legal/privacy/">Datenschutzrichtlinie von Apple</a>.</li>
        </ul>
        <p>Apple und Cloudflare haben ihren Sitz in den USA. Daten können deshalb auch dort verarbeitet werden. OpenFreeMap nennt für Cloudflare die Standardvertragsklauseln der EU als Grundlage.</p>

        <h2>Wie lange wir Daten speichern</h2>
        <p><strong>Konto und Aktivitäten:</strong> bis du dein Konto löschst. Das geht in der App unter Profil, „Konto löschen“. Dabei werden dein Konto, alle Aktivitäten, besuchten Orte, Passkeys, Anmeldungen, Sicherheitsereignisse, Gerätekennungen und der Zähler für Codes aus unserer Datenbank gelöscht.</p>
        <p><strong>Einzelne Aktivitäten:</strong> Sie lassen sich in der App noch nicht löschen. Schreib uns, dann löschen wir sie für dich.</p>
        <p><strong>Reste der Anmeldung:</strong> Benutzte und abgelaufene Codes, Passkey-Anfragen und Löschbestätigungen sowie beendete Anmeldungen löscht der Server automatisch, spätestens nach 24 Stunden. Das gilt auch für den Zähler, der die Zahl der Codes je E-Mail-Adresse begrenzt, und für Codes an eine Adresse, zu der kein Konto entstanden ist.</p>
        <p><strong>Sicherheitsereignisse:</strong> 90 Tage. Der Server löscht sie danach automatisch, spätestens nach weiteren 24 Stunden.</p>
        <p><strong>E-Mails an uns:</strong> bis dein Anliegen erledigt ist, sofern keine gesetzlichen Aufbewahrungspflichten bestehen. Rechtsgrundlage ist Art. 6 Abs. 1 lit. f DSGVO, das berechtigte Interesse ist die Antwort auf deine Anfrage.</p>

        <h2>Deine Rechte</h2>
        <p>Du hast das Recht auf Auskunft (Art. 15 DSGVO), Berichtigung (Art. 16), Löschung (Art. 17), Einschränkung der Verarbeitung (Art. 18) und Datenübertragbarkeit (Art. 20). Eine Einwilligung kannst du jederzeit widerrufen (Art. 7 Abs. 3). Eine E-Mail an ${mail} genügt.</p>
        <p>In der App kannst du unter Profil eine Datei mit deinem Konto, einer Übersicht deiner Aktivitäten und deinen besuchten Orten exportieren. Die vollständigen Strecken sind darin noch nicht enthalten. Du bekommst sie auf Anfrage per E-Mail.</p>
        ${rights.de}
        <p>Höhepunkte berechnet der Server automatisch. Entscheidungen mit rechtlicher oder ähnlich erheblicher Wirkung trifft er nicht.</p>

        <h2>Änderungen</h2>
        <p>Ändert sich, was die App verarbeitet, passen wir diese Erklärung an.</p>

        <p class="fine">Stand: 26. Dezember 2026</p>`
    },
    en: {
      title: "Privacy of the app",
      body: `
        <p>This policy covers the Staza app and the server it works with. The website has <a href="/privacy/">its own policy</a>. The <a href="/de/app-datenschutz/" hreflang="de">German version</a> is binding.</p>
        <p>In short: Staza turns your activities into videos and a glowing map. For this we store your email address and your tracks. Only you see them in the app, until you share something yourself. There are no ads and no analysis of your behaviour, and we do not sell data.</p>

        <h2>Controller</h2>
        ${at("Germany")}
        <p>Email: ${mail}</p>

        <h2>Account and sign-in</h2>
        <p>For your account we store your email address and a display name, which is made from the part of the address before the @. To sign you in, we send you a code that is valid for 10 minutes. We only store a check value of it.</p>
        <p>If you create a passkey, we store its public key, its identifier, technical details about the passkey and when it was last used. Your face, your fingerprint and the private key never reach us.</p>
        <p>For each sign-in we store when it began, was last used and expires. It ends after 30 days at the latest. We also record security events with their time, such as a sign-in or a new passkey. To stop anyone from guessing codes, we count requests per email address and, for a short time, per IP address.</p>
        <p><strong>Purpose:</strong> providing your account and protecting it against misuse.</p>
        <p><strong>Legal basis:</strong> Art. 6(1)(b) GDPR (contract of use) for account and sign-in, Art. 6(1)(f) GDPR for the protection against misuse. The legitimate interest is the security of the accounts.</p>
        <p>You cannot use the app without an email address.</p>

        <h2>Activities and tracks</h2>
        <p>When you choose a FIT or GPX file, the app sends it to our server. The server reads it and then deletes it. We store the sport, the title and description from the file, start, duration, distance, elevation gain and the track with the position, time and altitude of each point. We do not store other values in the file, such as your heart rate.</p>
        <p>From this the server works out your highlights, such as your longest climb, and the passes, castles, peaks and other places you visited. It also recognises whether you have already imported the same activity. In addition we store the light style you chose and whether you have looked at an activity.</p>
        <p class="legal__notice"><strong>Good to know:</strong> tracks can reveal where you live and when you are out. Other users cannot see them in Staza. A video you share does show your track and its surroundings.</p>
        <p><strong>Purpose:</strong> videos, highlights, visited places and your map.</p>
        <p><strong>Legal basis:</strong> Art. 6(1)(b) GDPR.</p>

        <h2>Import from Garmin (planned)</h2>
        <p>A connection to Garmin Connect is planned and not available yet. At present we receive no user data through it.</p>
        <p>The plan: you connect your Garmin account yourself and can disconnect it at any time. Garmin then sends us new activities, and we use them for the same purposes as a file you choose yourself. We will not ask for health data such as sleep or stress. We will add the details here before the connection starts.</p>

        <h2>Notifications</h2>
        <p>If you allow notifications, we store the device identifier that Apple issues for them, the version of the app and the language. A notification tells you that the video of an activity that arrived automatically is ready. It is delivered by Apple and can contain the distance and the highlight, but no place names.</p>
        <p><strong>Legal basis:</strong> your consent, Art. 6(1)(a) GDPR. You can withdraw it at any time in the settings of your iPhone. This does not affect what happened before. After you sign out, we send nothing more to the device.</p>

        <h2>Maps</h2>
        <p>For the map and the videos, your iPhone loads map sections directly from OpenFreeMap. The provider receives your IP address, the time, technical details about the app and the sections requested. They show the area you are looking at, which is mostly the surroundings of your tracks. It does not receive the track itself, your name or your email address.</p>
        <p>The operator is Hyperknot Software Kft., Petofi Sandor utca 48, 2724 Ujlengyel, Hungary, as a controller in its own right. The maps are delivered through Cloudflare. According to the operator, its access logs contain no IP addresses, its error logs may contain them, and both are deleted after 7 days. See <a href="https://openfreemap.org/privacy/">OpenFreeMap's privacy policy</a>.</p>
        <p><strong>Legal basis:</strong> Art. 6(1)(b) GDPR. Without map data there is neither a map nor a video.</p>

        <h2>What stays on your iPhone</h2>
        <p>Videos are made on your device. We do not receive them. If you share a video, you decide who gets it.</p>
        <p>On the device the app stores your sign-in in the keychain, preview pictures of your tracks and map sections it has loaded. When you sign out, it deletes the sign-in and the preview pictures. Map sections can stay in the cache until iOS empties it or you remove the app. This storage is necessary for the app to work (§ 25(2) no. 2 TDDDG, the German act on privacy in digital services).</p>
        <p>The app does not ask for the current location of your iPhone.</p>

        <h2>Running the server</h2>
        <p>With every request of the app, the server processes your IP address in order to answer. If an error occurs, it writes a technical message to a log. In some cases the message can relate to you. It is kept only as long as we need it to find the error.</p>
        <p><strong>Legal basis:</strong> Art. 6(1)(f) GDPR. The legitimate interest is running the server securely and without errors.</p>

        <h2>Who receives data</h2>
        <p>These companies work on our behalf and on our instructions:</p>
        <ul>
          <li><strong>Contabo GmbH</strong>, Welfenstraße 22, 81541 Munich, Germany: server and database of the app. Its subcontractor for running the data centre is Contabo France SAS, 2 rue Taunus, 67630 Lauterbourg, France.</li>
          <li><strong>ALL-INKL.COM – Neue Medien Münnich</strong>, owner René Münnich, Hauptstraße 68, 02742 Friedersdorf, Germany: sending the sign-in codes, and our mailbox.</li>
        </ul>
        <p>These receive data as controllers in their own right, as described above:</p>
        <ul>
          <li><strong>OpenFreeMap</strong> (Hyperknot Software Kft., Hungary), when your iPhone loads maps.</li>
          <li><strong>Apple</strong>, if you allow notifications. Apple itself is responsible for the App Store. <a href="https://www.apple.com/legal/privacy/">Apple's privacy policy</a> applies.</li>
        </ul>
        <p>Apple and Cloudflare are based in the USA, so data may be processed there as well. For Cloudflare, OpenFreeMap names the EU standard contractual clauses as the basis.</p>

        <h2>How long we keep data</h2>
        <p><strong>Account and activities:</strong> until you delete your account. You can do that in the app under Profile, “Delete account”. This deletes your account, all activities, visited places, passkeys, sign-ins, security events, device identifiers and the counter for codes from our database.</p>
        <p><strong>Single activities:</strong> they cannot be deleted in the app yet. Write to us and we will delete them for you.</p>
        <p><strong>Remains of the sign-in:</strong> the server automatically deletes used and expired codes, passkey requests and deletion confirmations as well as ended sign-ins, after 24 hours at the latest. This also applies to the counter that limits the number of codes per email address, and to codes sent to an address for which no account was created.</p>
        <p><strong>Security events:</strong> 90 days. After that the server deletes them automatically, within another 24 hours at the latest.</p>
        <p><strong>Emails to us:</strong> until your request is settled, unless the law requires us to keep them. The legal basis is Art. 6(1)(f) GDPR, the legitimate interest is answering your request.</p>

        <h2>Your rights</h2>
        <p>You have the right of access (Art. 15 GDPR), rectification (Art. 16), erasure (Art. 17), restriction of processing (Art. 18) and data portability (Art. 20). You can withdraw consent at any time (Art. 7(3)). An email to ${mail} is enough.</p>
        <p>In the app, under Profile, you can export a file with your account, an overview of your activities and your visited places. It does not contain the complete tracks yet. You get them by email on request.</p>
        ${rights.en}
        <p>The server works out highlights automatically. It makes no decisions with legal or similarly significant effects.</p>

        <h2>Changes</h2>
        <p>If what the app processes changes, we update this policy.</p>

        <p class="fine">Last updated: 26 December 2026</p>`
    }
  }
};

/** Puts one page into its template. `translateLandingTemplate` fills in what is left. */
export const fillLegalTemplate = (template: string, page: LegalPage, locale: Locale): string => {
  const { title, body } = texts[page][locale], paths = legalPaths[page];
  const values: Record<string, string> = { title, body, path: paths[locale], "path.en": paths.en, "path.de": paths.de };
  return template.replace(/\{\{landing\.legal\.([\w.]+)\}\}/g, (match, key: string) => values[key] ?? match);
};
