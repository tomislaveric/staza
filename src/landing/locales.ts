/** Every text of the landing page. The template names them as `{{landing.key}}`. */
export const en = {
  "landing.meta.title": "Staza: Go out and light up your world",
  "landing.meta.description": "Every ride, run and hike becomes a video with your personal highlight, and your map lights up wherever you have been. Coming soon to the App Store.",
  "landing.skip": "Skip to content",
  "landing.home": "Staza home",
  "landing.language.label": "Language",
  "landing.language.english": "English",
  "landing.language.german": "German",
  "landing.store": "Coming soon to the App Store",
  "landing.store.detail": "Free. For iPhone first, for Android later.",
  "landing.hero.title": "Go out and light up your world.",
  "landing.hero.text": "Every activity becomes a video with your personal highlight.",
  "landing.video.title": "Your day out becomes a film.",
  "landing.video.text": "Staza turns your ride, run or hike into a flight of light through the real surroundings. A gate of light stands where your highlight was: your 100th kilometre, your longest climb, your fastest kilometre.",
  "landing.video.source": "All it takes is a recording as a FIT or GPX file.",
  "landing.video.styles": "Choose your light",
  "landing.video.example": "Example of a video from the app: a trail of light runs through a city at night and through a gate of light that says 100 km.",
  "landing.video.pause": "Pause video",
  "landing.video.play": "Play video",
  "landing.style.sodium": "Gold",
  "landing.style.neon": "Neon",
  "landing.style.aurora": "Aurora",
  "landing.style.ember": "Ember",
  "landing.world.title": "Where you have been, it glows.",
  "landing.world.text": "Every activity leaves its trail on a dark map. You collect passes, castles and peaks on the way.",
  "landing.world.example": "Example map: trails in four colours light up one after another and pass peaks, castles and mountain passes.",
  "landing.place.peak": "Peak",
  "landing.place.pass": "Pass",
  "landing.place.castle": "Castle",
  "landing.torch.title": "What is still in the dark?",
  "landing.torch.text": "The flashlight reveals places you have not visited yet. Try it: move across the map with your mouse or finger.",
  "landing.torch.later": "The flashlight will come to the app later.",
  "landing.torch.example": "Dark example map. Move the light with the arrow keys.",
  "landing.torch.found": "{found} of {all} places found",
  "landing.torch.done": "All found. Now go there.",
  "landing.end.title": "Your world is still dark.",
  "landing.end.text": "Your first activity changes that.",
  "landing.footer.legal": "Legal",
  "landing.footer.imprint": "Imprint",
  "landing.footer.privacy": "Privacy",
  "landing.footer.appPrivacy": "App privacy",
  "landing.footer.credits": "Map data in the films:"
} as const;

export type LandingCopyKey = keyof typeof en;

export const de: Record<LandingCopyKey, string> = {
  "landing.meta.title": "Staza: Geh raus und erleuchte deine Welt",
  "landing.meta.description": "Jede Fahrt, jeder Lauf und jede Wanderung wird ein Video mit deinem persönlichen Höhepunkt, und deine Karte leuchtet überall, wo du warst. Bald im App Store.",
  "landing.skip": "Zum Inhalt springen",
  "landing.home": "Staza Startseite",
  "landing.language.label": "Sprache",
  "landing.language.english": "Englisch",
  "landing.language.german": "Deutsch",
  "landing.store": "Bald im App Store",
  "landing.store.detail": "Kostenlos. Zuerst für iPhone, später für Android.",
  "landing.hero.title": "Geh raus und erleuchte deine Welt.",
  "landing.hero.text": "Jede Aktivität wird ein Video mit deinem persönlichen Höhepunkt.",
  "landing.video.title": "Deine Tour wird zum Film.",
  "landing.video.text": "Staza macht aus deiner Fahrt, deinem Lauf oder deiner Wanderung einen Lichtflug durch die echte Umgebung. Wo dein Höhepunkt war, steht ein Tor aus Licht: dein 100. Kilometer, dein längster Anstieg, dein schnellster Kilometer.",
  "landing.video.source": "Dafür reicht eine Aufzeichnung als FIT- oder GPX-Datei.",
  "landing.video.styles": "Wähle dein Licht",
  "landing.video.example": "Beispiel für ein Video aus der App: Eine Lichtspur läuft durch eine nächtliche Stadt und durch ein Tor aus Licht mit der Aufschrift 100 km.",
  "landing.video.pause": "Video anhalten",
  "landing.video.play": "Video abspielen",
  "landing.style.sodium": "Gold",
  "landing.style.neon": "Neon",
  "landing.style.aurora": "Aurora",
  "landing.style.ember": "Ember",
  "landing.world.title": "Wo du warst, leuchtet es.",
  "landing.world.text": "Jede Aktivität hinterlässt ihre Spur auf einer dunklen Karte. Pässe, Burgen und Gipfel sammelst du unterwegs.",
  "landing.world.example": "Beispielkarte: Spuren in vier Farben leuchten nacheinander auf und führen an Gipfeln, Burgen und Pässen vorbei.",
  "landing.place.peak": "Gipfel",
  "landing.place.pass": "Pass",
  "landing.place.castle": "Burg",
  "landing.torch.title": "Was liegt noch im Dunkeln?",
  "landing.torch.text": "Mit der Taschenlampe spürst du Orte auf, an denen du noch nicht warst. Probier es aus: Fahr mit der Maus oder dem Finger über die Karte.",
  "landing.torch.later": "Die Taschenlampe kommt später in die App.",
  "landing.torch.example": "Dunkle Beispielkarte. Mit den Pfeiltasten bewegst du das Licht.",
  "landing.torch.found": "{found} von {all} Orten gefunden",
  "landing.torch.done": "Alle gefunden. Jetzt fahr hin.",
  "landing.end.title": "Deine Welt ist noch dunkel.",
  "landing.end.text": "Deine erste Aktivität ändert das.",
  "landing.footer.legal": "Rechtliches",
  "landing.footer.imprint": "Impressum",
  "landing.footer.privacy": "Datenschutz",
  "landing.footer.appPrivacy": "Datenschutz der App",
  "landing.footer.credits": "Kartendaten in den Filmen:"
};

export type LandingLocale = "en" | "de";
export const translations: Record<LandingLocale, Record<LandingCopyKey, string>> = { en, de };

const urls: Record<LandingLocale, string> = { en: "https://staza.world/", de: "https://staza.world/de/" };

const escapeHtml = (value: string): string =>
  value.replace(/&/g, "&amp;").replace(/"/g, "&quot;").replace(/</g, "&lt;").replace(/>/g, "&gt;");

/** Fills in the texts and addresses of one language. A name nobody knows stays, and the export refuses it. */
export const translateLandingTemplate = (template: string, locale: LandingLocale): string => {
  const values: Record<string, string> = {
    ...translations[locale],
    "landing.locale": locale,
    "landing.url": urls[locale],
    "landing.url.en": urls.en,
    "landing.url.de": urls.de,
    "landing.path": locale === "de" ? "/de/" : "/",
    // As in `legalPaths`. Imported there it would need an extension that Node and TypeScript spell differently.
    "landing.path.imprint": locale === "de" ? "/de/impressum/" : "/imprint/",
    "landing.path.privacy": locale === "de" ? "/de/datenschutz/" : "/privacy/",
    "landing.path.appPrivacy": locale === "de" ? "/de/app-datenschutz/" : "/app-privacy/"
  };
  return template
    .replace(/\{\{landing\.current\.(en|de)\}\}/g, (_match, language: string) => (language === locale ? 'aria-current="page"' : ""))
    .replace(/\{\{(landing\.[\w.]+)\}\}/g, (match, key: string) => (key in values ? escapeHtml(values[key]!) : match));
};
