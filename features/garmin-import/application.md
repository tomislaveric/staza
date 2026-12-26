# Application for the Garmin Connect Developer Program (Starter)

Texts for the fields of Garmin's [form](https://www.garmin.com/en-US/forms/StarterGarminConnectDeveloperAccess/), as read on 2026-12-26.
The user checks and submits them. Nothing has been submitted yet.

**Before submitting:** the privacy policy of the app has to be online at https://staza.world/app-privacy/ (workflow "Deploy landing", target `prod`).

## Short fields

| Field | Value |
|---|---|
| Company Name (legal name) | Tomislav Eric, as in the imprint (the user checks whether a registered name applies) |
| Company Website URL | https://staza.world |
| Company Privacy Policy URL | https://staza.world/app-privacy/ |
| Contact Name | Tomislav Eric |
| Job Title | Owner (the user confirms) |
| Email address | hello@staza.world |
| Address, City, Postal Code, Country | as in the [imprint](https://staza.world/imprint/) |
| Primary business service | Outdoor Navigation & Exploration |
| Industry | Outdoor Recreation |
| APIs | Activity API only |
| Connected Garmin users within 12 months | 100-1000 (the user's estimate decides) |
| Already in contact with Garmin | No (change it if that is wrong) |

## Overview of the application

> Provide a brief overview of your application, the user experience and how the APIs will be used.

```text
Staza is a mobile app for people who ride, run, hike or walk outdoors. It turns every activity into a short video: the real map lights up along the route, and the video celebrates the personal highlight of that activity, such as the longest climb so far. All activities together light up a personal dark map, and passes, castles and peaks along the way are collected. The iOS app is in testing through TestFlight; the App Store release is in preparation. Android is planned for later.

Planned user experience with Garmin:
1. In the app, the user chooses to connect Garmin and gives consent on Garmin's own page through OAuth 2.0.
2. The user records an activity with a Garmin device and syncs it with Garmin Connect as usual.
3. Garmin notifies our server about the new activity. The server fetches the activity file and works out the route, the highlight and the places visited.
4. The user receives a push notification that the video is ready. One tap opens it.
5. The user can disconnect Garmin in the app at any time.

Use of the APIs: we only request the Activity API. We need the activity file (FIT) with the route, times and altitude, plus the sport and the title of the activity. We do not need the Health API, Women's Health API, Training API or Courses API. We do not write anything to Garmin Connect.

Handling of the data: the file is deleted after it has been read. We store the sport, title and description, start, duration, distance, elevation gain and the track with position, time and altitude. Other values in the file, such as heart rate, are not stored. Within the app, only the user can see their activities. The video is made on the user's own phone, and only the user decides whether to share it. Users can delete their account with all activities in the app.

Reading the activity file, making the video and sending the notification already work in our test environment, tested with the developer's own account through the Garmin Connect Personal API. With access to the program we would build the connection for all users with OAuth 2.0 and Garmin's notifications, following the API brand guidelines.
```

## Business model

> Describe the business model for the products or services using this API access.

```text
Staza is free for its users. Importing activities, the videos, the map and the collection of places cost nothing, and connecting Garmin will be free as well.

There are no ads, and we do not sell, license or share activity data. Access to Garmin data will never be a paid feature.

There is no revenue at present. The only income we plan is the optional purchase of additional visual styles for videos and map. These styles only change the look; they do not depend on Garmin data and unlock no data.

Staza is developed and operated by Tomislav Eric, Karlsruhe, Germany (VAT ID DE263207626).
```

## Third parties

> Identify each contractor, hosting provider, technology vendor, or other third-party service that will process, analyze, or store Garmin device-sourced data.

```text
1. Contabo GmbH, Munich, Germany: hosting provider of our application server and database. Stores the activity data on our behalf. Its subcontractor for running the data centre is Contabo France SAS, Lauterbourg, France.

2. Apple (Apple Push Notification service): delivers the notification that a video is ready. The text can contain the distance and the highlight of the activity, but no route and no place names. Only if the user allows notifications.

3. OpenFreeMap (Hyperknot Software Kft., Hungary; delivered through Cloudflare): map data provider. The user's phone loads map sections directly from it. It receives no activity data, but the requested sections show the area of the route.

No analytics providers, no advertising networks and no AI providers process, analyze or store Garmin data. No other contractors have access to it.
```

## Points to know

- The form is meant for organisations. Garmin's [FAQ](https://developer.garmin.com/gc-developer-program/enterprise/program-faq/) names individual developers too.
  The contact must be allowed to represent the company.
- The Starter access brings no activities from before the connection.
- Free of charge and up to 1,000 users is reported by DC Rainmaker, not stated by Garmin on the pages read.
- Garmin's API brand guidelines can only be downloaded by agreeing to its Confidentiality Agreement & Terms of Use. The user has to do that. They are
  needed before stage 2 is built: they say how the app, and maybe the shared video, must name Garmin.
- What the texts promise binds stage 2: disconnecting in the app, only the Activity API, nothing paid around Garmin data.
