*==============================================================================
* table1_ihds2.do
*
* Recreates Table 1 ("Descriptive statistics") of Chari, Heath, Maertens &
* Fatima (2017, JDE 127: 42-55) using IHDS-II (2011-12) instead of IHDS-I.
* Companion to table1_replication.do (IHDS-I); same three columns:
*     (1) educated women                         (EW8 > 0)
*     (2) no education, NOT married pre-menarche
*     (3) no education, married before menarche ("child brides")
*
* Data: India Human Development Survey-II, 2011-12 (ICPSR 36151)
*   DS0003 Eligible Women -> almost everything (woman + household vars)
*   DS0001 Individual     -> woman's measured height (AP5, AP6)
*   DS0004 Birth History  -> age at first birth
*
* IHDS-I -> IHDS-II variable mapping
*   Household size      NPERSONS  -> NPERSONS
*   MPCE (Rs/month)     COPC      -> COPC / 12   (IHDS-II COPC is ANNUAL;
*                                                 nominal 2011-12 rupees)
*   Asset index (0-30)  HHASSETS  -> ASSETS2005  (same 30 items as IHDS-I)
*   Age                 EW5       -> EW6
*   Height (cm)         AP2       -> mean of AP5, AP6 (individual file)
*   Education (years)   EW7       -> EW8
*   Age at marriage     MH1A      -> MH1A
*   Age at cohabitation MH2A      -> MH1C
*   Age at menarche     MH2C      -> MH1E
*   Child bride         MH2D=2,3  -> MH1F=2,3
*   Married once        MH17A=1   -> MH15=1
*   Number of children  FH6       -> FH5CK
*   Age at first birth  CMC dates -> woman's age minus age of oldest child
*
* Differences from IHDS-I worth noting in the paper
*   - IHDS-II re-interviewed IHDS-I women who are now 50+. The paper's sample
*     is women aged 15-49, so by default we keep ages 15-49 (see $agecap).
*   - IHDS-II interviews ALL eligible women in a household (IHDS-I: one), so
*     every merge uses household ID + woman's person ID.
*   - Birth history gives 2-digit birth years (1989-2012) or approximate age
*     for older children, so age at first birth is approximate.
*==============================================================================

version 14
clear all
set more off
capture log close

*------------------------------------------------------------------------------
* 0. Paths and options
*------------------------------------------------------------------------------
global root  "C:/Users/MDW522-CAF.ICICLE/Downloads/.dta_files"
global ihds2 "$root/IHDS2"            // folder containing 36151-000X-Data.dta
global out   "$root/output"
capture mkdir "$out"

global region "India"                 // "India" = all states; "NE" = North-East
global agecap 1                       // 1 = keep women aged 15-49 (as in paper)

log using "$out/table1_ihds2_$region.log", replace text

*------------------------------------------------------------------------------
* 1. Woman's height (individual file)
*------------------------------------------------------------------------------
use IDHH PERSONID AP5 AP6 using "$ihds2/36151-0001-Data.dta", clear
egen height = rowmean(AP5 AP6)
replace height = . if height < 100 | height > 200   // clear measurement errors
keep IDHH PERSONID height
tempfile ht
save `ht'

*------------------------------------------------------------------------------
* 2. Interview date per woman (needed to age children in birth history)
*------------------------------------------------------------------------------
use IDHH PERSONID CD3Y CD3M using "$ihds2/36151-0003-Data.dta", clear
tempfile intv
save `intv'

*------------------------------------------------------------------------------
* 3. Age of oldest child (birth history)
*------------------------------------------------------------------------------
use IDHH EW3 BH5A BH5B BH6A BH6B using "$ihds2/36151-0004-Data.dta", clear
rename EW3 PERSONID                   // EW3 = roster ID of the mother
merge m:1 IDHH PERSONID using `intv', keep(match) nogenerate

* Births 1989-2012: 2-digit year (89-99 = 1989-1999, 0-12 = 2000-2012)
gen birthyr = cond(BH5B <= 12, 2000 + BH5B, 1900 + BH5B) if !missing(BH5B)
gen birthmo = cond(missing(BH5A), 6.5, BH5A)   // mid-year if month unknown
gen childage = (CD3Y + CD3M/12) - (birthyr + birthmo/12) if !missing(birthyr)

* Older births: approximate age in years (+ months; 88 = don't know)
replace childage = BH6A + cond(BH6B < 12, BH6B, 0)/12 ///
    if missing(childage) & !missing(BH6A)

collapse (max) oldestchild = childage, by(IDHH PERSONID)
tempfile fb
save `fb'

*------------------------------------------------------------------------------
* 4. Eligible women file
*------------------------------------------------------------------------------
use IDHH PERSONID STATEID NPERSONS COPC ASSETS2005 EW6 EW8 ///
    MH1A MH1C MH1E MH1F MH15 FH5CK ///
    using "$ihds2/36151-0003-Data.dta", clear

replace MH1E = . if MH1E < 9          // implausible menarche ages

*------------------------------------------------------------------------------
* 5. Analysis sample (same rules as the paper)
*------------------------------------------------------------------------------
keep if MH15 == 1                     // married only once
keep if MH1A < 40                     // married before age 40 (drops missing)
if $agecap == 1 keep if inrange(EW6, 15, 49)
if "$region" == "NE" keep if inrange(STATEID, 11, 18)  // Sikkim, Arunachal,
                                      // Nagaland, Manipur, Mizoram, Tripura,
                                      // Meghalaya, Assam
count
display as text "Analysis sample ($region): " r(N) " women"

merge 1:1 IDHH PERSONID using `fb', keep(master match) nogenerate
merge 1:1 IDHH PERSONID using `ht', keep(master match) nogenerate

*------------------------------------------------------------------------------
* 6. Variables (same names as the IHDS-I do-file)
*------------------------------------------------------------------------------
rename NPERSONS   hhsize
gen    mpce     = COPC / 12           // annual -> monthly
rename ASSETS2005 assets
rename EW6        age
rename EW8        educ
rename MH1A       agemar
rename MH1C       agecoh
rename MH1E       menarche
rename FH5CK      nkids

gen afb = floor(age - oldestchild)
replace afb = . if afb < 10 | afb > 49 // implausible values

label var hhsize   "Household size"
label var mpce     "Monthly per capita consumption (rupees)"
label var assets   "Household asset index"
label var age      "Age"
label var height   "Height (cm)"
label var educ     "Education (years)"
label var agemar   "Age at marriage"
label var agecoh   "Age at cohabitation"
label var menarche "Age at menarche"
label var afb      "Age at first birth"
label var nkids    "Number of children"

gen byte childbride = inlist(MH1F, 2, 3)

gen byte sample = .
replace sample = 1 if educ > 0 & educ < .
replace sample = 2 if educ == 0 & childbride == 0
replace sample = 3 if educ == 0 & childbride == 1
label define samplelbl 1 "Educated" 2 "No education" ///
                       3 "No education, married before menarche"
label values sample samplelbl
tab sample, missing

*------------------------------------------------------------------------------
* 7. Build Table 1
*------------------------------------------------------------------------------
local vars hhsize mpce assets age height educ agemar agecoh menarche afb nkids
local nv : word count `vars'

matrix T = J(`nv' + 1, 6, .)
local r = 0
foreach v of local vars {
    local ++r
    forvalues s = 1/3 {
        quietly summarize `v' if sample == `s'
        matrix T[`r', 2*`s' - 1] = r(mean)
        matrix T[`r', 2*`s']     = r(sd)
    }
}
forvalues s = 1/3 {
    quietly count if sample == `s'
    matrix T[`nv' + 1, 2*`s' - 1] = r(N)
}
matrix rownames T = `vars' N
matrix colnames T = mean1 sd1 mean2 sd2 mean3 sd3

display _n as text "Table 1 -- Descriptive statistics (IHDS-II, 2011-12, $region)"
display as text "Cols: (1) Educated | (2) No education | (3) No educ., married before menarche"
matlist T, format(%9.2f) border(rows)

*------------------------------------------------------------------------------
* 8. Export to LaTeX ([H] keeps the table in place; works with multicols
*    as long as you \end{multicols} before \input-ing it)
*------------------------------------------------------------------------------
local bs = char(92)
local eol "`bs'`bs'"
if "$region" == "NE" local where "North-East India"
else                 local where "India"

file open tab using "$out/table1_ihds2_$region.tex", write replace
file write tab "`bs'begin{table}[H]`bs'centering`bs'small" _n
file write tab "`bs'caption{Descriptive statistics, IHDS-II (2011--12), `where'}" ///
               "`bs'label{tab:table1_ihds2_$region}" _n
file write tab "`bs'begin{tabular}{lcccccc}" _n "`bs'hline" _n
file write tab " & `bs'multicolumn{2}{c}{Educated}" ///
               " & `bs'multicolumn{2}{c}{No education}" ///
               " & `bs'multicolumn{2}{c}{No education, married} `eol'" _n
file write tab " & & & & & `bs'multicolumn{2}{c}{before menarche} `eol'" _n
file write tab " & Mean & S.D. & Mean & S.D. & Mean & S.D. `eol' `bs'hline" _n

local r = 0
foreach v of local vars {
    local ++r
    if "`v'" == "hhsize" file write tab ///
        "`bs'multicolumn{7}{l}{`bs'textit{Household characteristics}} `eol'" _n
    if "`v'" == "age" file write tab ///
        "`bs'multicolumn{7}{l}{`bs'textit{Woman characteristics}} `eol'" _n
    local lab : variable label `v'
    file write tab "`bs'quad `lab'"
    forvalues c = 1/6 {
        file write tab " & " %9.2f (T[`r', `c'])
    }
    file write tab " `eol'" _n
}
local n = `nv' + 1
file write tab "`bs'hline" _n "Observations"
forvalues s = 1/3 {
    file write tab " & `bs'multicolumn{2}{c}{" %9.0fc (T[`n', 2*`s' - 1]) "}"
}
file write tab " `eol'" _n "`bs'hline" _n "`bs'end{tabular}" _n
file write tab "`bs'par`bs'footnotesize Notes: Consumption in nominal 2011--12 rupees; " ///
               "asset index uses the 30 IHDS-I items. Women aged 15--49, married once, " ///
               "married before age 40." _n
file write tab "`bs'end{table}" _n
file close tab
display as text "LaTeX table written to $out/table1_ihds2_$region.tex"

*------------------------------------------------------------------------------
* 9. For reference: pooled sample (all three groups)
*------------------------------------------------------------------------------
display _n as text "Pooled sample ($region)"
tabstat `vars', statistics(mean sd n) columns(statistics) format(%9.2f)

log close
