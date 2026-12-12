# Kerala railway station verification

The bundled directory is a pinned, offline subset of the Indian Railways station directory mirrored by DataMeet. It contains Kerala-tagged stations plus explicitly identified Kerala stations whose original records have a null state field. The snapshot is:

- [DataMeet Indian Railways station directory](https://github.com/datameet/railways/blob/e0c538a1e41ae5eace454d2818902e1065608e16/stations.json) (CC0; `stations.json` blob `1745fc7b227bd45ae548dfa5668c95758ac37a4a`).
- The same station-code/name records are cross-checked against the [Indian Railway Data mirror](https://github.com/prasenjit-27/Indian-Railway-Data/blob/1dc0ddbc6a06b09ef69d4825ff3127c1f29640fa/stations.json) (MIT).
- Official Indian Railways reference: [National Train Enquiry System](https://enquiry.indianrail.gov.in/mntes/) and [Southern Railway](https://sr.indianrailways.gov.in/). The application does not depend on live access to those sites.

`assets/data/kerala_stations.json` is the committed source. Run `python tool/generate_stations.py` to regenerate the Dart directory and the Edge Function verification list. The application never accepts an AI-invented station code: it must exist in the bundled directory. Ambiguous city names (for example Kochi/Ernakulam and Palakkad/Palghat) are not silently mapped to a nearest station. A user-confirmed mapping takes precedence for future imports.

The snapshot is intentionally not presented as a live railway timetable or an exhaustive list of every halt. Unknown places are preserved and marked for review; no station is substituted automatically.
