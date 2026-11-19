*==============================================================================
* table1_replication.do
*
* Replicates Table 1 ("Descriptive statistics") of
*   Chari, A.V., Heath, R., Maertens, A. & Fatima, F. (2017). "Causal effect of
*   maternal age at marriage on child wellbeing: Evidence from India."
*   Journal of Development Economics 127: 42-55.
*
* Data: India Human Development Survey I, 2005 (ICPSR 22626)
*   DS0001 Individual    -> woman's measured height (AP2)
*   DS0002 Household     -> household vars + eligible-woman module (EW, MH, FH)
*   DS0006 Birth history -> date of first birth (BH4C)
*
* NOTE ON COLUMN 1
*   The paper labels column 1 "Full sample", but its numbers (e.g. education
*   mean 8.18, SD 3.44; no zero-education women) can only be reproduced with
*   women who have ANY schooling. The three columns are mutually exclusive:
*     (1) educated women                       (EW7 > 0)
*     (2) no education, NOT married pre-menarche
*     (3) no education, married before menarche ("child brides")
*   The true pooled full sample (all three groups) is also printed at the end.
*
* NOTE ON SAMPLE SIZE
*   Married once & married before 40 gives 32,755 women (paper: 32,741).
*   The text's "18,795" uneducated women appears to be a typo: the data
*   give ~13,950, consistent with the paper's Table 2 (N = 13,457).
*==============================================================================

version 14
clear all
set more off
capture log close

*------------------------------------------------------------------------------
* 0. Paths -- set root to the folder where the repo is cloned
*------------------------------------------------------------------------------
global root  "."          // e.g. "C:/Users/me/Extension_Menstrual_Age_Effect_on_Child_Health"
global ihds1 "$root/.dta files/IHDS 1/IHDS 1 dta Files"
global out   "$root/output"
capture mkdir "$out"

log using "$out/table1_replication.log", replace text

global hhkey STATEID DISTID PSUID HHID HHSPLITID

*------------------------------------------------------------------------------
* 1. Woman's height (individual file)
*------------------------------------------------------------------------------
use $hhkey PERSONID AP2 using "$ihds1/22626-0001-Data.dta", clear
rename PERSONID EW3                       // EW3 = eligible woman's person ID
rename AP2 height
replace height = . if height <= 0         // negative values are IHDS missing codes
tempfile ht
save `ht'

*------------------------------------------------------------------------------
* 2. Date of first birth (birth history; one eligible woman per household)
*------------------------------------------------------------------------------
use $hhkey BH4C using "$ihds1/22626-0006-Data.dta", clear
keep if BH4C > 0 & !missing(BH4C)         // BH4C = imputed birth date (CMC)
collapse (min) firstbirth_cmc = BH4C, by($hhkey)
tempfile fb
save `fb'

*------------------------------------------------------------------------------
* 3. Household file with eligible-woman module
*------------------------------------------------------------------------------
use $hhkey NPERSONS COPC HHASSETS EW3 EW5 EW6C EW7 ///
    MH1A MH2A MH2C MH2D MH17A FH6 ///
    using "$ihds1/22626-0002-Data.dta", clear

* IHDS uses -1 to -7 as missing-value codes
foreach v of varlist COPC EW3 EW5 EW6C EW7 MH1A MH2A MH2C MH2D MH17A FH6 {
    quietly replace `v' = . if `v' < 0
}
replace EW7  = . if EW7 > 15              // one out-of-range education code
replace EW6C = . if EW6C == 0

*------------------------------------------------------------------------------
* 4. Analysis sample (paper, Section 2)
*------------------------------------------------------------------------------
keep if MH17A == 1                        // married only once
keep if MH1A < 40                         // married before age 40 (drops missing)
count
display as text "Analysis sample: " r(N) " women (paper reports 32,741)"

merge 1:1 $hhkey     using `fb', keep(master match) nogenerate
merge 1:1 $hhkey EW3 using `ht', keep(master match) nogenerate

*------------------------------------------------------------------------------
* 5. Variables
*------------------------------------------------------------------------------
rename NPERSONS hhsize
rename COPC     mpce
rename HHASSETS assets
rename EW5      age
rename EW7      educ
rename MH1A     agemar
rename MH2A     agecoh
rename MH2C     menarche
rename FH6      nkids

* Age at first birth in completed years (closest match to the paper)
gen afb = floor((firstbirth_cmc - EW6C) / 12)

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

* Child bride = menarche after marriage (before or after gauna)
gen byte childbride = inlist(MH2D, 2, 3)

gen byte sample = .
replace sample = 1 if educ > 0 & educ < .
replace sample = 2 if educ == 0 & childbride == 0
replace sample = 3 if educ == 0 & childbride == 1
label define samplelbl 1 "Educated" 2 "No education" ///
                       3 "No education, married before menarche"
label values sample samplelbl
tab sample, missing                       // missing = education not reported

*------------------------------------------------------------------------------
* 6. Build Table 1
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
forvalues s = 1/3 {                        // last row: number of women
    quietly count if sample == `s'
    matrix T[`nv' + 1, 2*`s' - 1] = r(N)
}
matrix rownames T = `vars' N
matrix colnames T = mean1 sd1 mean2 sd2 mean3 sd3

display _n as text "Table 1 -- Descriptive statistics (IHDS-I, 2005)"
display as text "Cols: (1) Educated | (2) No education | (3) No educ., married before menarche"
matlist T, format(%9.2f) border(rows)

*------------------------------------------------------------------------------
* 7. Export to LaTeX
*------------------------------------------------------------------------------
local bs = char(92)                        // backslash
local eol "`bs'`bs'"

file open tab using "$out/table1.tex", write replace
file write tab "`bs'begin{table}[htbp]`bs'centering" _n
file write tab "`bs'caption{Descriptive statistics}`bs'label{tab:table1}" _n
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
file write tab " `eol'" _n "`bs'hline" _n "`bs'end{tabular}" _n "`bs'end{table}" _n
file close tab
display as text "LaTeX table written to $out/table1.tex"

*------------------------------------------------------------------------------
* 8. For reference: the true pooled full sample (all three groups)
*------------------------------------------------------------------------------
display _n as text "Pooled full sample (all women in analysis sample)"
tabstat `vars', statistics(mean sd n) columns(statistics) format(%9.2f)

log close
