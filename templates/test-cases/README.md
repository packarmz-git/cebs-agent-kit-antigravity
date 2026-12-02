# PLACEHOLDER - QA test case template (to be replaced)

**Status: placeholder.** The official QA test-case template is coming from the QA owner. Until then
`TestCases-template.csv` here is a stand-in with the kit's columns.

To swap in the official template:
1. Replace `templates/test-cases/TestCases-template.csv` with the official file (keep the file name, or change
   `ppmTestCaseTemplate` in `config.json` to the new file name).
2. If the columns differ, keep `TC_ID` and `AC_ID` (the testcases gate checks that every AC id is referenced).

The QA Lead's downloadable file for `PPM/TestCases/` is built from this template; `templates/TestCases_Template.csv`
stays the working CSV format the agents fill in `<item>/test-cases/`.
