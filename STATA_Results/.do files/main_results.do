*==============================================================================
* main_results.do
*
* Main results table for the ECO403 extension of
*   Chari, Heath, Maertens & Fatima (2017), JDE 127: 42-55.
*
*   Columns   (1) IHDS-I  India  OLS        <- replication
*             (2) IHDS-I  India  IV
*             (3) IHDS-II India  OLS        <- update
*             (4) IHDS-II India  IV
*             (5) IHDS-II India  IV, Age at marriage x North-East  <- extension
*             (6) IHDS-I + IHDS-II pooled, IV x North-East   (optional: $pooled)
*
*   Panel A   First stage (women): age at menarche -> age at marriage,
*             Kleibergen-Paap F; in (5)-(6) also menarche x NE and the
*             Sanderson-Windmeijer F for each endogenous variable.
*   Panels    Four headline outcomes from Chari et al. (chosen in advance):
*             Vaccinations completed, Weight-for-height z (under 5),
*             Currently enrolled (ages 6-18), Test score (ages 8-11).
*
*   Every regression: district FE, caste FE, mother's age and height
*   (+ child age for child-level outcomes), SEs clustered by PSU.
*   NE = Sikkim, Arunachal, Nagaland, Manipur, Mizoram, Tripura, Meghalaya,
*   Assam (STATEID 11-18, same codes in both waves).
*
* Construction notes (checked against the paper in a separate replication):
*   - Women: married once, married before 40 (IHDS-II: also aged 15-49).
*   - Vaccinations: BCG + DPT3 + polio3 + measles. Card dates if the card was
*     seen, otherwise mother's recall (missing recall = not completed).
*     IHDS-I: last two births since 2000. IHDS-II: last birth since 2005
*     (IHDS-II has no next-to-last birth module).
*   - Enrolled: never attended school = not enrolled.
*   - Test score: reading level 0-4 by default ($testvar = "math" for 0-3).
*   - Weight-for-height: WHO 2006 standard via zscore06; |z| > 5 dropped.
*
* Required packages (installed automatically below if missing):
*   ftools reghdfe ivreg2 ranktest ivreghdfe zscore06
*==============================================================================

version 15
clear all
set more off
capture log close

*------------------------------------------------------------------------------
* 0. Paths and options
*------------------------------------------------------------------------------
global root  "C:/Users/MDW509-CAF/Documents/GitHub/Extension_Menstrual_Age_Effect_on_Child_Health/.dta_files"
global ihds1 "$root/IHDS1/IHDS1_dtafiles"   // 22626-0001, -0002, -0006
global ihds2 "$root/IHDS2"                 // 36151-0001, -0003, -0004
global out   "$root/output"
global build "$out/build"
capture mkdir "$out"
capture mkdir "$build"

global pooled  1          // 1 = add column 6 (pooled IHDS-I + IHDS-II)
global testvar "read"     // "read" (0-4) or "math" (0-3)

log using "$out/main_results.log", replace text

capture which require                 // needed by reghdfe 6.x
if _rc net install require, ///
    from("https://raw.githubusercontent.com/sergiocorreia/stata-require/master/src/")
foreach p in ftools reghdfe ivreg2 ranktest ivreghdfe zscore06 {
    capture which `p'
    if _rc ssc install `p', replace
}

global hhkey STATEID DISTID PSUID HHID HHSPLITID

*==============================================================================
* PART 1. BUILD IHDS-I (2005)
*==============================================================================

*--- 1a. Mother's height -------------------------------------------------------
use $hhkey PERSONID AP2 using "$ihds1/22626-0001-Data.dta", clear
rename PERSONID EW3
rename AP2 mheight
replace mheight = . if mheight <= 0
tempfile ht1
save `ht1'

*--- 1b. Women ------------------------------------------------------------------
local vacc1 LB1A LB20 LB21A LB21E LB21H LB21I LB24 LB25 LB26A LB27 ///
            NL1A NL20 NL21A NL21E NL21H NL21I NL24 NL25 NL26A NL27
use $hhkey EW3 EW5 MH1A MH2C MH17A ID13 CD2C `vacc1' ///
    using "$ihds1/22626-0002-Data.dta", clear

* Card dates are stored as text (e.g. "100102"); a date > 0 = vaccine given
foreach v in LB21A LB21E LB21H LB21I NL21A NL21E NL21H NL21I {
    capture confirm string variable `v'
    if !_rc {
        gen double `v'_n = real(`v')
        drop `v'
        rename `v'_n `v'
    }
}
* IHDS-I uses negative numbers as missing-value codes
foreach v of varlist EW3 EW5 MH1A MH2C MH17A ID13 LB1A LB20 LB24 LB25 LB26A ///
                     LB27 NL1A NL20 NL24 NL25 NL26A NL27 {
    quietly replace `v' = . if `v' < 0
}

keep if MH17A == 1 & MH1A < 40
merge 1:1 $hhkey EW3 using `ht1', keep(master match) nogenerate

gen agemar   = MH1A
gen menarche = MH2C
gen mage     = EW5
gen caste    = ID13
gen wave     = 1
save "$build/women1_raw.dta", replace

*--- 1c. Vaccinations (one row per birth: last and next-to-last) ---------------
foreach p in LB NL {
    use "$build/women1_raw.dta", clear
    keep if `p'1A > 0 & `p'1A < .
    gen byte card = (`p'20 == 2)
    gen byte vacc_card = (`p'21A > 0 & `p'21A < .) & (`p'21E > 0 & `p'21E < .) ///
                       & (`p'21H > 0 & `p'21H < .) & (`p'21I > 0 & `p'21I < .)
    gen byte vacc_rec  = (`p'24 == 1) & (`p'25 >= 3 & `p'25 < .) ///
                       & (`p'26A >= 3 & `p'26A < .) & (`p'27 == 1)
    gen vacc = cond(card, vacc_card, vacc_rec)
    tempfile v_`p'
    save `v_`p''
}
use `v_LB', clear
append using `v_NL'
keep STATEID DISTID PSUID wave agemar menarche mage mheight caste vacc
save "$build/vacc1.dta", replace

*--- 1d. Children of these women (resident household members) ------------------
use $hhkey RO0 BH4C using "$ihds1/22626-0006-Data.dta", clear
keep if RO0 > 0 & RO0 < .
rename RO0 PERSONID
duplicates drop $hhkey PERSONID, force
tempfile bh1
save `bh1'

use $hhkey PERSONID RO3 RO5 RO9 AP2 AP4 ED3 ED4 TA7LVL TA8LVL ///
    using "$ihds1/22626-0001-Data.dta", clear
foreach v of varlist RO3 RO5 RO9 AP2 AP4 ED3 ED4 TA7LVL TA8LVL {
    quietly replace `v' = . if `v' < 0
}
keep if RO9 > 0 & RO9 < .
rename RO9 EW3                                 // mother's roster ID
merge m:1 $hhkey EW3 using "$build/women1_raw.dta", ///
    keepusing(agemar menarche mage mheight caste wave CD2C) keep(match) nogenerate
merge m:1 $hhkey PERSONID using `bh1', keep(master match) nogenerate

gen agem   = CD2C - BH4C                       // child age in months
gen cage   = RO5
gen sex    = RO3
gen height = AP2 if AP2 > 0
gen weight = AP4 if AP4 > 0
gen enrol  = ED4
replace enrol = 0 if ED3 == 0                  // never attended = not enrolled
gen read   = TA7LVL
gen math   = TA8LVL
keep STATEID DISTID PSUID wave agemar menarche mage mheight caste ///
     agem cage sex height weight enrol read math
save "$build/kids1.dta", replace

use "$build/women1_raw.dta", clear
keep STATEID DISTID PSUID wave agemar menarche mage mheight caste
save "$build/women1.dta", replace

*==============================================================================
* PART 2. BUILD IHDS-II (2011-12)
*==============================================================================

*--- 2a. Mother's height ---------------------------------------------------------
use IDHH PERSONID AP5 AP6 using "$ihds2/36151-0001-Data.dta", clear
egen mheight = rowmean(AP5 AP6)
replace mheight = . if mheight < 100 | mheight > 200
keep IDHH PERSONID mheight
tempfile ht2
save `ht2'

*--- 2b. Women --------------------------------------------------------------------
use IDHH PERSONID STATEID DISTID PSUID EW6 MH1A MH1E MH15 ID13 CD3Y CD3M ///
    LB1A LB33 LB34ADATE LB34EDATE LB34HDATE LB34IDATE LB37 LB38 LB39 LB40 ///
    using "$ihds2/36151-0003-Data.dta", clear
keep if MH15 == 1 & MH1A < 40 & inrange(EW6, 15, 49)
replace MH1E = . if MH1E < 9                    // implausible menarche ages
merge 1:1 IDHH PERSONID using `ht2', keep(master match) nogenerate

gen agemar   = MH1A
gen menarche = MH1E
gen mage     = EW6
gen caste    = ID13
gen wave     = 2
save "$build/women2_raw.dta", replace

*--- 2c. Vaccinations (last birth since 2005) ---------------------------------------
keep if LB1A > 0 & LB1A < .
gen byte card = (LB33 == 2)
gen byte vacc_card = !missing(LB34ADATE) & !missing(LB34EDATE) ///
                   & !missing(LB34HDATE) & !missing(LB34IDATE)
gen byte vacc_rec  = (LB37 == 1) & (LB38 >= 3 & LB38 < .) ///
                   & (LB39 >= 3 & LB39 < .) & (LB40 == 1)
gen vacc = cond(card, vacc_card, vacc_rec)
keep STATEID DISTID PSUID wave agemar menarche mage mheight caste vacc
save "$build/vacc2.dta", replace

*--- 2d. Children ----------------------------------------------------------------------
use IDHH BH2 BH5A BH5B using "$ihds2/36151-0004-Data.dta", clear
keep if BH2 > 0 & BH2 < .
rename BH2 KID                                  // child's roster ID
duplicates drop IDHH KID, force
tempfile bh2
save `bh2'

use IDHH PERSONID RO3 RO5 RO10 AP5 AP6 AP8 AP9 ED4 ED5 TA8B TA9B ///
    using "$ihds2/36151-0001-Data.dta", clear
rename PERSONID KID
rename RO10 PERSONID                            // mother's roster ID
keep if PERSONID > 0 & PERSONID < .
merge m:1 IDHH PERSONID using "$build/women2_raw.dta", ///
    keepusing(STATEID DISTID PSUID agemar menarche mage mheight caste wave CD3Y CD3M) ///
    keep(match) nogenerate
merge m:1 IDHH KID using `bh2', keep(master match) nogenerate

* Birth year is 2 digits (89-99 = 1989-99, 0-12 = 2000-12)
gen birthyr = cond(BH5B <= 12, 2000 + BH5B, 1900 + BH5B) if !missing(BH5B)
gen birthmo = cond(missing(BH5A), 6.5, BH5A)
gen agem    = (CD3Y*12 + CD3M) - (birthyr*12 + birthmo)
gen cage    = RO5
gen sex     = RO3
egen height = rowmean(AP5 AP6)
egen weight = rowmean(AP8 AP9)
replace height = . if height <= 0
replace weight = . if weight <= 0
gen enrol   = ED5
replace enrol = 0 if ED4 == 0                   // never attended = not enrolled
gen read    = TA8B
gen math    = TA9B
keep STATEID DISTID PSUID wave agemar menarche mage mheight caste ///
     agem cage sex height weight enrol read math
save "$build/kids2.dta", replace

use "$build/women2_raw.dta", clear
keep STATEID DISTID PSUID wave agemar menarche mage mheight caste
save "$build/women2.dta", replace

*==============================================================================
* PART 3. STACK WAVES, COMMON VARIABLES
*==============================================================================
foreach f in women vacc kids {
    use "$build/`f'1.dta", clear
    append using "$build/`f'2.dta"

    egen dist = group(STATEID DISTID)           // same 2001 district codes
    egen psu  = group(STATEID DISTID PSUID)
    gen byte NE = inrange(STATEID, 11, 18)
    gen agemar_ne = agemar * NE
    gen men_ne    = menarche * NE
    label var agemar    "Age at marriage"
    label var agemar_ne "Age at marriage x NE"

    if "`f'" == "kids" {
        * WHO weight-for-height z-score, children under 5
        gen long cid = _n
        preserve
            keep if inrange(agem, 0, 59) & !missing(height, weight, sex)
            keep cid agem sex height weight
            zscore06, a(agem) s(sex) h(height) w(weight) male(1) female(2)
            replace whz06 = . if whz06 < -5 | whz06 > 5   // also clears 99 codes
            keep cid whz06
            tempfile z
            save `z'
        restore
        merge 1:1 cid using `z', nogenerate
        rename whz06 whz
        drop cid
    }
    save "$build/`f'.dta", replace
}

*==============================================================================
* PART 4. ESTIMATION
*==============================================================================
global ctrl  "mage mheight"
global ncol = cond($pooled == 1, 6, 5)

* Column definitions
local w_1 "wave == 1"
local w_2 "wave == 1"
local w_3 "wave == 2"
local w_4 "wave == 2"
local w_5 "wave == 2"
local w_6 "inlist(wave, 1, 2)"
local fe_1 "dist caste"
local fe_2 "dist caste"
local fe_3 "dist caste"
local fe_4 "dist caste"
local fe_5 "dist caste"
local fe_6 "dist#wave caste#wave"

*--- Panel A: first stage, women ---------------------------------------------------
* Rows: 1 b(menarche) 2 se 3 b(menarche x NE) 4 se 5 F(agemar) 6 SW F(agemar x NE) 7 N
matrix FS = J(7, 6, .)
use "$build/women.dta", clear
set seed 403
gen double fs_y = runiform()        // placeholder outcome: first-stage stats
                                    // do not depend on the outcome variable
foreach c in 2 4 {
    reghdfe agemar menarche $ctrl if `w_`c'', absorb(`fe_`c'') vce(cluster psu)
    matrix FS[1, `c'] = _b[menarche]
    matrix FS[2, `c'] = _se[menarche]
    matrix FS[7, `c'] = e(N)
    ivreghdfe fs_y $ctrl (agemar = menarche) if `w_`c'', ///
        absorb(`fe_`c'') cluster(psu)
    matrix FS[5, `c'] = e(widstat)                   // Kleibergen-Paap F
}
forvalues c = 5/$ncol {
    reghdfe agemar menarche men_ne $ctrl if `w_`c'', absorb(`fe_`c'') vce(cluster psu)
    matrix FS[1, `c'] = _b[menarche]
    matrix FS[2, `c'] = _se[menarche]
    matrix FS[3, `c'] = _b[men_ne]
    matrix FS[4, `c'] = _se[men_ne]
    matrix FS[7, `c'] = e(N)
    capture noisily ivreghdfe fs_y $ctrl (agemar agemar_ne = menarche men_ne) ///
        if `w_`c'', absorb(`fe_`c'') cluster(psu) ffirst
    capture {
        matrix F1 = e(first)
        matrix FS[5, `c'] = F1[rownumb(F1, "SWF"), colnumb(F1, "agemar")]
        matrix FS[6, `c'] = F1[rownumb(F1, "SWF"), colnumb(F1, "agemar_ne")]
    }
    if _rc display as error "Sanderson-Windmeijer F not returned for column `c'"
}
matrix list FS, format(%9.3f)

*--- Outcome panels ------------------------------------------------------------------
* Outcome: dataset, sample restriction, child-age control
local d_vacc  "vacc"
local s_vacc  "1"
local a_vacc  ""
local d_whz   "kids"
local s_whz   "inrange(agem, 0, 59)"
local a_whz   "cage"
local d_enrol "kids"
local s_enrol "inrange(cage, 6, 18)"
local a_enrol "cage"
local d_$testvar "kids"
local s_$testvar "inrange(cage, 8, 11)"
local a_$testvar "cage"

local outcomes vacc whz enrol $testvar

* Rows: 1 b 2 se 3 b(xNE) 4 se 5 b(NE total) 6 se 7 N 8 mean
foreach o of local outcomes {
    matrix R_`o' = J(8, 6, .)
    use "$build/`d_`o''.dta", clear

    forvalues c = 1/$ncol {
        local cond "if `w_`c'' & `s_`o''"
        if inlist(`c', 1, 3) {
            reghdfe `o' agemar $ctrl `a_`o'' `cond', absorb(`fe_`c'') vce(cluster psu)
        }
        else if inlist(`c', 2, 4) {
            ivreghdfe `o' $ctrl `a_`o'' (agemar = menarche) `cond', ///
                absorb(`fe_`c'') cluster(psu)
        }
        else {
            ivreghdfe `o' $ctrl `a_`o'' (agemar agemar_ne = menarche men_ne) `cond', ///
                absorb(`fe_`c'') cluster(psu)
            matrix R_`o'[3, `c'] = _b[agemar_ne]
            matrix R_`o'[4, `c'] = _se[agemar_ne]
            lincom agemar + agemar_ne
            matrix R_`o'[5, `c'] = r(estimate)
            matrix R_`o'[6, `c'] = r(se)
        }
        matrix R_`o'[1, `c'] = _b[agemar]
        matrix R_`o'[2, `c'] = _se[agemar]
        matrix R_`o'[7, `c'] = e(N)
        quietly summarize `o' if e(sample), meanonly
        matrix R_`o'[8, `c'] = r(mean)
    }
    matrix list R_`o', format(%9.3f)
}

*==============================================================================
* PART 5. LATEX TABLE
*==============================================================================
local bs  = char(92)
local dol = char(36)                  // dollar sign for LaTeX math mode
local eol "`bs'`bs'"

* Helper: coefficient with stars, and standard error in parentheses
capture program drop wcoef
program define wcoef
    args fh b se
    if missing(`b') {
        file write `fh' " & "
        exit
    }
    local dol = char(36)
    local t = abs(`b' / `se')
    local st ""
    if `t' > 1.645 local st "^{*}"
    if `t' > 1.960 local st "^{**}"
    if `t' > 2.576 local st "^{***}"
    file write `fh' " & `dol'" %6.3f (`b') "`st'`dol'"
end
capture program drop wse
program define wse
    args fh b se
    if missing(`b') file write `fh' " & "
    else file write `fh' " & (" %5.3f (`se') ")"
end
capture program drop wnum
program define wnum
    args fh x fmt
    local dol = char(36)
    if missing(`x')  file write `fh' " & "
    else if `x' < 0  file write `fh' " & `dol'" `fmt' (`x') "`dol'"  // true minus sign
    else             file write `fh' " & " `fmt' (`x')
end

local lab_vacc  "Vaccinations completed"
local lab_whz   "Weight-for-height z-score (under 5)"
local lab_enrol "Currently enrolled (ages 6--18)"
local lab_read  "Reading score, 0--4 (ages 8--11)"
local lab_math  "Math score, 0--3 (ages 8--11)"
local panels "B C D E"

local cols = "l" + "c" * $ncol
file open tab using "$out/main_results.tex", write replace
file write tab "`bs'begin{table}[H]`bs'centering`bs'footnotesize" _n
file write tab "`bs'caption{Age at marriage and child outcomes: replication, update and North-East extension}" _n
file write tab "`bs'label{tab:main}" _n
file write tab "`bs'begin{tabular}{`cols'}" _n "`bs'hline" _n
file write tab " & (1) & (2) & (3) & (4) & (5)"
if $ncol == 6 file write tab " & (6)"
file write tab " `eol'" _n "Data & IHDS-I & IHDS-I & IHDS-II & IHDS-II & IHDS-II"
if $ncol == 6 file write tab " & Pooled"
file write tab " `eol'" _n "Method & OLS & IV & OLS & IV & IV`dol'`bs'times`dol'NE"
if $ncol == 6 file write tab " & IV`dol'`bs'times`dol'NE"
file write tab " `eol' `bs'hline" _n

* Panel A
file write tab "`bs'multicolumn{`=$ncol+1'}{l}{`bs'textit{Panel A: First stage (dep. var.: age at marriage)}} `eol'" _n
file write tab "Age at menarche"
forvalues c = 1/$ncol {
    wcoef tab FS[1,`c'] FS[2,`c']
}
file write tab " `eol'" _n
forvalues c = 1/$ncol {
    wse tab FS[1,`c'] FS[2,`c']
}
file write tab " `eol'" _n "Age at menarche `dol'`bs'times`dol' NE"
forvalues c = 1/$ncol {
    wcoef tab FS[3,`c'] FS[4,`c']
}
file write tab " `eol'" _n
forvalues c = 1/$ncol {
    wse tab FS[3,`c'] FS[4,`c']
}
file write tab " `eol'" _n "F-stat: age at marriage"
forvalues c = 1/$ncol {
    wnum tab FS[5,`c'] %6.1f
}
file write tab " `eol'" _n "F-stat: age at marriage `dol'`bs'times`dol' NE"
forvalues c = 1/$ncol {
    wnum tab FS[6,`c'] %6.1f
}
file write tab " `eol'" _n "Women"
forvalues c = 1/$ncol {
    wnum tab FS[7,`c'] %9.0fc
}
file write tab " `eol' `bs'hline" _n

* Outcome panels
local i = 0
foreach o of local outcomes {
    local ++i
    local P : word `i' of `panels'
    file write tab "`bs'multicolumn{`=$ncol+1'}{l}{`bs'textit{Panel `P': `lab_`o''}} `eol'" _n
    file write tab "Age at marriage`dol'^{`bs'dagger}`dol'"
    forvalues c = 1/$ncol {
        wcoef tab R_`o'[1,`c'] R_`o'[2,`c']
    }
    file write tab " `eol'" _n
    forvalues c = 1/$ncol {
        wse tab R_`o'[1,`c'] R_`o'[2,`c']
    }
    file write tab " `eol'" _n "Age at marriage `dol'`bs'times`dol' NE"
    forvalues c = 1/$ncol {
        wcoef tab R_`o'[3,`c'] R_`o'[4,`c']
    }
    file write tab " `eol'" _n
    forvalues c = 1/$ncol {
        wse tab R_`o'[3,`c'] R_`o'[4,`c']
    }
    file write tab " `eol'" _n "Total effect in NE"
    forvalues c = 1/$ncol {
        wcoef tab R_`o'[5,`c'] R_`o'[6,`c']
    }
    file write tab " `eol'" _n
    forvalues c = 1/$ncol {
        wse tab R_`o'[5,`c'] R_`o'[6,`c']
    }
    file write tab " `eol'" _n "Observations"
    forvalues c = 1/$ncol {
        wnum tab R_`o'[7,`c'] %9.0fc
    }
    file write tab " `eol'" _n "Mean of dep. var."
    forvalues c = 1/$ncol {
        wnum tab R_`o'[8,`c'] %6.3f
    }
    file write tab " `eol' `bs'hline" _n
}

* Bottom rows
foreach r in "District FE" "Caste FE" "Mother's age and height" {
    file write tab "`r'"
    forvalues c = 1/$ncol {
        file write tab " & Yes"
    }
    file write tab " `eol'" _n
}
file write tab "`bs'hline" _n "`bs'end{tabular}" _n
local c56 = cond($ncol == 6, "(5)--(6)", "(5)")
local tm  "`dol'`bs'times`dol'"
file write tab "`bs'par`bs'vspace{2pt}`bs'parbox{`bs'textwidth}{`bs'scriptsize Notes: "
file write tab "IV columns instrument age at marriage with age at menarche; in columns `c56',"
file write tab " age at marriage `tm' NE is instrumented with age at menarche `tm' NE."
file write tab " `dol'^{`bs'dagger}`dol'In columns `c56', the effect outside the North-East"
file write tab " (NE: Sikkim, Arunachal Pradesh, Nagaland, Manipur, Mizoram, Tripura, Meghalaya, Assam);"
file write tab " total NE effect = sum of the two rows. Panel A: Kleibergen--Paap F in (2) and (4),"
file write tab " Sanderson--Windmeijer F in `c56'."
if $ncol == 6 file write tab " Column (6): district-by-wave and caste-by-wave FE."
file write tab " Women married once, before age 40 (IHDS-II: aged 15--49)."
file write tab " Vaccinations: last two births since 2000 (IHDS-I), last birth since 2005 (IHDS-II)."
file write tab " Child-level regressions control for child age."
file write tab " Outcomes are the four headline results of Chari et al.`bs' (2017), chosen before estimation."
file write tab " SEs clustered by PSU. * p`dol'<`dol'0.10, ** p`dol'<`dol'0.05, *** p`dol'<`dol'0.01.}" _n
file write tab "`bs'end{table}" _n
file close tab
display as text "Table written to $out/main_results.tex"

*==============================================================================
* PART 6. FIGURE: effect outside NE (beta1) vs total NE effect (beta1+beta2)
*   Uses the matrices R_<outcome> from Part 4 (no re-estimation):
*     rows 1-2 = beta1 and SE, rows 5-6 = beta1+beta2 and SE
*     column 5 = IHDS-II, column 6 = pooled IHDS-I + IHDS-II
*==============================================================================
local plab_vacc  "Vaccinations completed"
local plab_whz   "Weight-for-height z-score"
local plab_enrol "Currently enrolled"
local plab_read  "Reading score (0-4)"
local plab_math  "Math score (0-3)"

clear
set obs `= 4 * 2 * ($ncol - 4)'           // outcomes x {India, NE} x columns
gen oid = .
gen ne  = .
gen col = .
gen b   = .
gen se  = .

local r = 0
local k = 0
foreach o of local outcomes {
    local ++k
    label define olab `k' "`plab_`o''", add
    forvalues c = 5/$ncol {
        foreach g in 0 1 {                     // 0 = rest of India, 1 = NE
            local ++r
            local rb = cond(`g' == 0, 1, 5)    // matrix row of the estimate
            replace oid = `k'                in `r'
            replace ne  = `g'                in `r'
            replace col = `c'                in `r'
            replace b   = R_`o'[`rb', `c']   in `r'
            replace se  = R_`o'[`rb'+1, `c'] in `r'
        }
    }
}
label values oid olab

gen lo = b - 1.96 * se                         // 95% confidence interval
gen hi = b + 1.96 * se

* Vertical position of each estimate within a panel (top to bottom)
gen ypos = .
replace ypos = 4 if col == 5 & ne == 0         // Rest of India, IHDS-II
replace ypos = 3 if col == 5 & ne == 1         // North-East,    IHDS-II
replace ypos = 2 if col == 6 & ne == 0         // Rest of India, pooled
replace ypos = 1 if col == 6 & ne == 1         // North-East,    pooled

twoway ///
    (rcap lo hi ypos if ne == 0, horizontal lcolor(navy)) ///
    (scatter ypos b  if ne == 0, mcolor(navy) msymbol(O)) ///
    (rcap lo hi ypos if ne == 1, horizontal lcolor(maroon)) ///
    (scatter ypos b  if ne == 1, mcolor(maroon) msymbol(D)), ///
    by(oid, xrescale cols(2) note("") legend(off) graphregion(color(white))) ///
    xline(0, lpattern(dash) lcolor(gs8)) ///
    ylabel(4 "Rest of India, IHDS-II" 3 "North-East, IHDS-II" ///
           2 "Rest of India, pooled"  1 "North-East, pooled", ///
           angle(0) labsize(small) nogrid) ///
    yscale(range(0.5 4.5)) ytitle("") ///
    xtitle("IV effect of one more year of delayed marriage") ///
    subtitle(, size(small) fcolor(gs14))

graph export "$out/fig_ne_effects.pdf", replace
graph export "$out/fig_ne_effects.png", replace width(2400)

log close
