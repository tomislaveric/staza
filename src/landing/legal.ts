/** Imprint and privacy policy of the landing page. German is the binding version. */
export type LegalPage = "imprint" | "privacy";
type Locale = "en" | "de";

export const legalPages: LegalPage[] = ["imprint", "privacy"];

/** Addresses as seen by visitors. The pages link to each other and to the other language with them. */
export const legalPaths: Record<LegalPage, Record<Locale, string>> = {
  imprint: { en: "/imprint/", de: "/de/impressum/" },
  privacy: { en: "/privacy/", de: "/de/datenschutz/" }
};

const address = `<address>
          Tomislav Eric<br />
          Teutschneureuter Str. 63b<br />
          76149 Karlsruhe<br />
          {{country}}
        </address>`;
const mail = '<a href="mailto:hello@staza.world">hello@staza.world</a>';
const at = (country: string): string => address.replace("{{country}}", country);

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
        <p>Diese Erklärung gilt für die Website staza.world. Die App ist noch nicht veröffentlicht und bekommt eine eigene Erklärung.</p>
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
        <p class="legal__notice"><strong>Widerspruchsrecht nach Art. 21 DSGVO:</strong> Soweit wir Daten auf Grundlage eines berechtigten Interesses verarbeiten, kannst du aus Gründen, die sich aus deiner besonderen Situation ergeben, jederzeit widersprechen.</p>
        <p>Du kannst dich außerdem bei einer Datenschutz-Aufsichtsbehörde beschweren. Für uns zuständig ist der <a href="https://www.baden-wuerttemberg.datenschutz.de/">Landesbeauftragte für den Datenschutz und die Informationsfreiheit Baden-Württemberg</a>, Heilbronner Straße 35, 70191 Stuttgart.</p>
        <p>Automatisierte Entscheidungen oder Profiling gibt es nicht.</p>

        <p class="fine">Stand: 26. Dezember 2026</p>`
    },
    en: {
      title: "Privacy",
      body: `
        <p>This policy covers the website staza.world. The app has not been released yet and will get a policy of its own. The <a href="/de/datenschutz/" hreflang="de">German version</a> is binding.</p>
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
        <p class="legal__notice"><strong>Right to object under Art. 21 GDPR:</strong> where we process data on the basis of a legitimate interest, you can object at any time on grounds relating to your particular situation.</p>
        <p>You can also lodge a complaint with a data protection authority. The one responsible for us is the <a href="https://www.baden-wuerttemberg.datenschutz.de/">State Commissioner for Data Protection and Freedom of Information Baden-Württemberg</a>, Heilbronner Straße 35, 70191 Stuttgart, Germany.</p>
        <p>There is no automated decision-making or profiling.</p>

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
