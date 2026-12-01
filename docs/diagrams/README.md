# Diagrams

The diagrams of Recinto are made with [Archify](https://github.com/tt-a1i/archify). Each diagram
has four files in this folder.

| Diagram | Source | Interactive version | Images for the README |
|---|---|---|---|
| Architecture | [recinto-architecture.json](recinto-architecture.json) | [recinto-architecture.html](recinto-architecture.html) | [light](recinto-architecture-light.svg), [dark](recinto-architecture-dark.svg) |
| Developer flow | [recinto-developer-flow.json](recinto-developer-flow.json) | [recinto-developer-flow.html](recinto-developer-flow.html) | [light](recinto-developer-flow-light.svg), [dark](recinto-developer-flow-dark.svg) |

- The JSON file is the source. Change the diagram there.
- The HTML file is the output of Archify. It is one file with no external resource. GitHub shows
  its source, so download it and open it in a browser. Each part of the diagram links to the lines
  of this repository that prove it.
- The SVG files are exports of the HTML file. The README embeds them, because GitHub does not
  render the HTML file.

## Change a diagram

1. Edit the JSON file. A `sources` entry names a file and a line range at the commit of
   `meta.repository.revision`. When the lines move, set the revision to a newer commit and correct
   the ranges.
2. Build and check the HTML file. Run the command from the root of this repository, with the path
   of your Archify copy. The command validates the JSON file, renders it, and checks the result in
   a real browser.

   ```sh
   node <archify>/bin/archify.mjs finalize architecture docs/diagrams/recinto-architecture.json docs/diagrams/recinto-architecture.html --repo-root . --quality showcase --json --out-dir .archify/architecture
   node <archify>/bin/archify.mjs finalize workflow docs/diagrams/recinto-developer-flow.json docs/diagrams/recinto-developer-flow.html --repo-root . --quality showcase --json --out-dir .archify/workflow
   ```

3. Export the images. Open the HTML file in a browser, open the **Export** menu and download the
   light SVG and the dark SVG. Save them in this folder with the names of the table above.

Archify writes its receipts to `.archify/` and a `*.delivery.json` file next to the HTML file.
`.gitignore` keeps both out of the repository.
