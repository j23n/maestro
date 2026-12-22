# Landing page

The page at https://j23n.github.io/maestro/. `make site` builds it into `.build/site/`, and
`.github/workflows/pages.yml` deploys it from `main`. To look at it, run `make site` and open
`.build/site/index.html`.

- `index.html` holds the copy for both languages. A part marked `data-for="it"` or `data-for="de"` shows
  only while that language is picked. `tools/build_site.py` fills the `{{…}}` fields.
- `passages.json` holds the sentences a visitor can tap, with their help. The sentences must be in a
  released text, or the build stops.
- `links.json` holds the links that change (below).
- `style.css` starts with the colors and fonts.
- `logo.svg` and `logo.png` (512 px) are the logo. Replace both when it changes.
- `faces/` holds the people and the maestro, who smiles at a right answer. `collections/` holds an icon per
  collection, named after its folder; a collection without one shows only its name.
- `fonts/` holds Young Serif for titles, Figtree for the interface and Source Serif 4 for reading, with their
  licenses. Apple devices read in New York instead.

The text lists and their counts come from each collection's `pack.yaml`, so a release updates the page.

## Sign-up

- **TestFlight:** put the group's public link in `links.json` as `testflight`.
- **Waitlist:** put the Keila form's address (`https://<keila>/forms/<id>`) in `links.json` as `waitlist`.
  While it's empty the page has no waitlist. The form has one field, the email, and it's posted
  straight to Keila. In the form's settings in Keila:
  - Turn on double opt-in, and set its page to `https://j23n.github.io/maestro/?waitlist=confirm#join`.
  - Set the success page to `https://j23n.github.io/maestro/?waitlist=joined#join`.
  - Turn the captcha off, or visitors have to fill in the form a second time on Keila's own page.
