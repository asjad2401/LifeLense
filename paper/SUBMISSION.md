# ACM HEALTH submission: Life Lense

Target: **ACM Transactions on Computing for Healthcare (HEALTH), Special Section on
Human-Centered Computing in Healthcare.** Rolling submissions; **last new submission date:
1 February 2027.** Submit at <https://mc.manuscriptcentral.com/acmhealth> and pick the paper
type "Special Section on Human-Centered Computing in Healthcare". Author guidelines:
<https://health.acm.org/authors.cfm>.

Fit with the call: topic 3 ("novel system designs that address specific health problems
and the implications this reveals on system design or adoption") and topic 2 (local
constraints: Pakistan, connectivity, language). Domains: *managing disabilities*, *global
health*, *home healthcare*, *human dimensions of health data privacy*.

## Build the PDF

No LaTeX is installed on this machine, so the paper is delivered as source.

- **Overleaf (easiest):** zip the `paper/` folder, then New Project > Upload Project. The
  `acmart` class is preinstalled. Compile with pdfLaTeX.
- **Locally:** install TeX Live or MacTeX, then run `latexmk -pdf main.tex` in `paper/`.

## Before submitting: required work

The call says papers must "deeply engage with the health context", and that papers using
health only to motivate a technology are out of scope. A system description alone will
very likely be rejected. Everything marked `[TODO: …]` in red in the PDF must be done:

1. **Formative study (Section 3).** Interviews or observation with blind and low-vision
   people, family caregivers and local organization staff, to ground requirements R1-R7.
2. **User study (Section 6).** Get ethics (IRB) approval first. The protocol is in the
   paper. Replace the protocol text with the method and results. **Do not submit the
   placeholder results.**
3. **On-device measurements (Section 5.2).** Latency, frames per second, battery use and
   memory on 2-3 low-cost phones.
4. **Real-world distance validation (Section 5.1).** Record frames of real obstacles at
   measured distances to back up the simulation.
5. **Urdu OCR accuracy (Section 4.2)** on printed Naskh and Nastaliq: medicine labels,
   bills, books.
6. **PKR model:** dataset size, splits and **test-set** results, plus photos taken by
   blind participants. The paper currently reports validation metrics only (P 0.974,
   R 0.949, mAP@50 0.978, mAP@50-95 0.900, 100 epochs).
7. **Related work:** add Urdu speech/OCR, Pakistani currency recognition and recent
   smartphone obstacle-detection work. **Verify every reference in `references.bib`**
   (they were written from memory) and add DOIs.
8. Authors, affiliations, emails, acknowledgements, funding, repository URL.
9. Decide single or double blind; for double blind add `anonymous` to the
   `\documentclass` options and anonymize the repository link.

## Also required by the call

- [ ] The corresponding author completes the **reviewer volunteer form** linked in the
      call for papers (the authors together volunteer to review at least three
      submissions). Guest editors will not send the paper out for review without it.
- [ ] Cover letter (optional but recommended): two paragraphs on fit with the special
      section (health context, managing disabilities in a low-resource, multilingual
      setting).
- [ ] Check the ACM rights form and the ORCID of each author.

## Reproducibility material

- Source code: this repository.
- Distance simulation: `dart run tools/sim_distance.dart` (seeded, prints Table 2).
- Tests: `flutter test` (140 tests).
- Screens: `test/goldens/*.png` (rendered from the real UI by `test/ui_screens_test.dart`).
