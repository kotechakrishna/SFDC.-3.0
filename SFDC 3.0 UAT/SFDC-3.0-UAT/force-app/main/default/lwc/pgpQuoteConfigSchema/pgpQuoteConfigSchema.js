/**
 * Single source of truth for the Configure Quote screens.
 *
 * Every parameter in the wireframe is a row definition below. `path` is the
 * Salesforce field it binds to. Paths that are not in the org yet come back from
 * ConfigureQuoteController as "missing"; those rows still render (with the static
 * `defaultValue`) and accept input, but the value is kept in memory only and shown
 * with a dashed "pending" style. Once the field is created, the row binds and saves
 * with no code change. To remap a parameter, change its `path` here.
 *
 * Whether a row is editable or greyed out is NOT set here - it comes from the field
 * lists in c/pgpQuoteFieldAccess.
 *
 * Row definition:
 *   key          unique id (also used by calc formulas)
 *   label        text shown on screen (headerLabel overrides it in the header card)
 *   source       PRODUCT | CUSTOMER | SAP | FORMULA | USER  (see c/pgpSourceBadge)
 *   scope        'line' (QuoteLineItem field) | 'product' (Product2 via the line)
 *                | 'pricing' (Quote_Line_Pricing__c, the line's Is_MOQ__c = false record)
 *                | 'quote' (Quote field) | 'calc' (computed on screen)
 *   path         field API path relative to the scope's record
 *   fallbackPath shown when `path` is empty or not created yet
 *   input        control used when editable: 'text' | 'number' | 'date' | 'select'
 *                (optional - derived from `format` when omitted)
 *   format       'currency' | 'number' | 'date' | 'text'
 *   options      static picklist values (used until / unless the org field supplies them)
 *   defaultValue shown while the field is not created yet
 *   seedPath     SAP referential field shown as the hint when the quoted value is empty
 *   shared       true = the value belongs to the product, so it is written to every MOQ tier
 *   calc         (n) => number, where n(key) returns another row's numeric value
 *   requires     { key, notIn, label } - row is greyed out and counts as 0 in formulas
 *                while row `key` is blank or one of `notIn` on the same line (Decoration Type --None--)
 *   hint         small grey text after the label, e.g. '(Material Master)'
 *   placeholder  text shown in an empty input / the empty picklist option
 *   help         tooltip text (formulas)
 */
import { SOURCES } from 'c/pgpSourceBadge';

const S = Object.fromEntries(Object.keys(SOURCES).map((k) => [k, k]));

/** Statuses in which lines may be edited (QLI Before Save flow locks the others). */
export const EDITABLE_STATUSES = ['Draft', 'Costing Pricing Rejected'];

export const DECO_PROCESSES = [
    'ACCESSORY GLUEING', 'BAND PASTING', 'BAND PASTING ON FLINT BOTTLE', 'BOTTLE GRINDING', 'CANE WORK',
    'CANE WORK ON FLINT BOTTLE', 'CLEANING', 'COATING', 'DECAL', 'DECORATION', 'DIAMOND STUDDING',
    'DIGITAL PRINTING', 'DIGITAL PRINTING ON FLINT BOTTLE', 'EXTERNAL METALLIZING',
    'EXTERNAL METALLIZING ON FLINT BOTTLE', 'FABRIC SLEEVE', 'FABRIC SLEEVE ON FLINT BOTTLE', 'FROSTING',
    'GLUEING', 'GRINDING & POLISHING', 'HFS', 'INK TRANSFER LABEL', 'INTERNAL COATING', 'INTERNAL METALLIZING',
    'INTERNAL METALLIZING ON FLINT BOTTLE', 'LASER CUTTING', 'LASER ENGRAVING', 'LESSER CUTTING',
    'LIGHT FROSTING', 'LIP LACQUERING', 'MANUAL PAINTING', 'MASKING', 'METALLIC JACKET',
    'METALLIC JACKET ON FLINT BOTTLE', 'METALLIC LABEL', 'METALLIC LABEL ON FLINT BOTTLE', 'METALLIZING',
    'ONLY PVC COATING', 'PAD PRINTING', 'PARTIAL METALLIZATION', 'PLAIN', 'POWDER COATING', 'PRINTING',
    'PS LABEL', 'PVC COATING', 'PVC LABEL', 'PVC LABEL ON FLINT BOTTLE', 'PYROSIL', 'RINSING', 'RUBBER LABEL',
    'RUBBER LABEL ON FLINT BOTTLE', 'SAND BLASTING', 'SLEEVING', 'SUBLIMATION', 'SUBLIMATION ON FLINT BOTTLE',
    'UV COATING', 'WASHING', 'WATER TRANSFER', 'WOODEN JACKET', 'WOODEN JACKET ON FLINT BOTTLE'
];

const opts = (values) => values.map((v) => ({ value: v, label: v }));

/** Quote fields the logic needs besides the rows. */
const QUOTE_LOGIC_FIELDS = ['Name', 'Status', 'Fetch_Quote_Price__c', 'CurrencyIsoCode', 'Account.Name', 'Sold_to__c', 'CSR__c', 'Revision_Number__c', 'Previous_Quote__r.Name'];

// ------------------------------------------------------------------ rows

/**
 * Help text (the (i) next to each field label): where the value comes from and what it
 * is used for. One entry per row key.
 */
export const HELP = {
    // Quote
    quoteNo: 'Source: Quote (auto-number). Use: unique quote reference shown to the customer.',
    status: 'Source: Quote approval process. Use: fields can be edited only while the quote is Draft or Costing Pricing Rejected.',
    currency: 'Source: Quote (from the Opportunity). Use: currency of every price on this screen.',
    expiry: 'Source: Quote, set by the Quote flow (approval date + 1 month). Use: date until which the quoted prices are valid.',
    lineCount: 'Source: Quote (count of line items). Use: number of line items on this quote.',
    grandTotal: 'Source: Quote (Total Price + Tax + Shipping & Handling). Use: overall quote value.',
    shippingFrom: 'Source: Quote. Use: dispatch location; drives the Incoterm.',
    packaging: 'Source: Quote Packaging (copied from the Opportunity when the quote is created; one value for the whole quote). Use: packaging requirement, printed on the quote PDF.',
    pricingMethod: 'Source: set by Configure Quote when you save from the Product-Based or MOQ-Based screen. Use: how this quote is priced (one value per quote); the quote PDF follows it.',
    // Product information
    custPartDesc: 'Source: customer, entered by the rep. Use: customer\'s own description of the part, printed on the quote.',
    pgpPartDesc: 'Source: Product master (product name). Use: PGP description of the bottle.',
    materialNo: 'Source: Product master (SAP material number = Product Code). Use: identifies the PGP material in SAP.',
    drawingNo: 'Source: Product master (SAP). Use: PGP technical drawing reference.',
    neckFinish: 'Source: Product master (SAP). Use: neck / closure finish of the bottle.',
    glassType: 'Source: Product master (SAP). Use: glass type of the bottle.',
    glassColour: 'Source: Product master (SAP). Use: glass colour (e.g. Flint, Amber).',
    weight: 'Source: Product master (SAP). Use: bottle weight in grams.',
    materialCategory: 'Source: Product master (SAP material data). Use: material category of the bottle.',
    marketSegment: 'Source: Product master (Line of Business). Use: market segment, e.g. LS, CP, SP.',
    firePolish: 'Source: Product master (SAP material data). Use: whether the bottle is fire-polished.',
    pdi: 'Source: Product master (SAP material data). Use: PDI value of the product.',
    // Pricing
    refPrice: 'Source: SAP material master, condition Z000 (filled by Sync Prices). Use: standard / budgeted price per 1000 pcs.',
    customerRef: 'Source: SAP price master for this customer, condition A000 (filled by Sync Prices). Use: customer reference price per 1000 pcs.',
    plainGlass: 'Source: sales rep; hint shows the SAP customer reference price. Use: quoted plain glass price per 1000 pcs, first part of every total.',
    moq: 'Source: Quote Line quantity. Use: minimum order quantity of this line.',
    // Decoration
    decorationType: 'Source: sales rep. Use: Yes = this line is decorated and the decoration price fields below are shown; No / blank = no decoration (fields hidden, count as 0).',
    printing: 'Source: SAP / costing, or entered manually if SAP has no price. Use: printing price per 1000 pcs, added to Total Price.',
    coating: 'Source: SAP / costing, or entered manually if SAP has no price. Use: coating price per 1000 pcs, added to Total Price.',
    hfs: 'Source: SAP / costing, or entered manually if SAP has no price. Use: hot foil stamping price per 1000 pcs, added to Total Price.',
    metallization: 'Source: SAP / costing, or entered manually if SAP has no price. Use: metallization price per 1000 pcs, added to Total Price.',
    frosting: 'Source: SAP / costing, or entered manually if SAP has no price. Use: frosting price per 1000 pcs, added to Total Price.',
    otherDeco1: 'Source: sales rep (SAP decoration process list). Use: an extra decoration process.',
    otherDeco1Price: 'Source: sales rep. Use: price per 1000 pcs of Other Decoration 1, added to Total Price.',
    otherDeco2: 'Source: sales rep (SAP decoration process list). Use: a second extra decoration process.',
    otherDeco2Price: 'Source: sales rep. Use: price per 1000 pcs of Other Decoration 2, added to Total Price.',
    // Totals
    totalPer1000: 'Calculated: Plain Glass + Printing + Coating + Hot Foil + Metallization + Frosting + Other Decoration 1 + Other Decoration 2. Use: price per 1000 pcs.',
    totalAfterTax: 'Calculated: Total Price x (1 + (Tax % + Tariff %) / 100). Use: final price per 1000 pcs including tax and tariff.',
    moqTotal: 'Calculated: Plain Glass + all decoration prices + Packing / Palletisation. Use: total price per 1000 pcs on the MOQ screen.',
    moqAfterTax: 'Calculated: Total Price x (1 + (Tax % + Tariff %) / 100). Use: final MOQ price per 1000 pcs including tax and tariff.',
    totalDev: 'Calculated: Deco Tooling + Glass Tooling. Use: one-time development charges (totals bar).',
    // Commercial terms
    paymentTerms: 'Source: Quote (from the customer account). Use: payment terms for glass, sent to SAP and printed on the quote.',
    paymentTermCommercial: 'Source: sales rep. Use: payment term for the commercial order, printed on the quote.',
    incoterm: 'Source: Quote (copied from the Opportunity when the quote is created), editable. Use: delivery terms sent to SAP.',
    incoLocation: 'Source: sales rep (Quote). Use: place named with the Incoterm, e.g. port or city.',
    // Packing & logistics
    packingPallet: 'Source: sales rep; hint shows SAP C000 (Packing Charges). Use: packing / palletisation price per 1000 pcs.',
    palletType: 'Source: Quote Line (sales rep). Use: pallet used for shipping; sent to SAP.',
    palletMethod: 'Source: customer Account (Pallet Pricing Method), read-only here. Use: Included = pallet price is part of the price; Separate = pallet charged separately (Pallet Charge).',
    palletCharge: 'Source: Quote Line Pallet Charge (sales rep; copied from the Opportunity Product). Shown only when the Account Pallet Pricing Method = Separate. Use: pallet charge printed in the Price Quotation.',
    palletUom: 'Source: product Unit of Measure (SAP pallet rows PAL/5PL/PL*/PJ*). Use: pick the pallet; sets Qty per pallet and Pallet height. One pallet auto-selects.',
    qtyPerPallet: 'Source: pieces of the selected pallet UOM (editable). Use: pieces per pallet; used for Qty per 40 FCL.',
    palletsPerFcl: 'Source: entered by the rep (not in SAP). Use: pallets in a 40 ft container; used for Qty per 40 FCL.',
    qtyPerFcl: 'Calculated: Qty per Pallet x No of Pallets in 40 FCL. Use: pieces per full 40 ft container.',
    containersYear: 'Calculated: Annual volume / Qty per container (1 decimal). Shown only for a single-product quote; otherwise blank.',
    palletHeight: 'Source: selected pallet UOM (value + unit). Read-only.',
    palletWeight: 'Source: selected pallet UOM (gross weight + unit). Read-only.',
    storageCharges: 'Source: sales rep; hint shows SAP B000 (Warehousing). Use: quoted storage charge.',
    // Development & tooling
    devConfig: 'Source: sales rep, default PGP. Use: Amortization Charges - PGP = development cost is included in the final price (no tooling captured); Customer / Both = the tooling fields below are shown and charged.',
    decoTooling: 'Source: sales rep / costing. Use: one-time decoration tooling charge.',
    glassTooling: 'Source: sales rep / costing. Use: one-time glass mould tooling charge.',
    devPaymentTerm: 'Source: sales rep. Use: payment terms for development and tooling charges.',
    // Terms & lead times
    sort: 'Source: existing Quote Line Item field Sort (A / B / C / L), editable by the sales rep. Use: shown on the quote line and the Price Quotation PDF.',
    taxPct: 'Source: default for the customer country (Quote Tax Setting: GST / VAT / Sales Tax), editable per line. Use: turns Total Price into Total Price After Taxes.',
    tariffPct: 'Source: default for the customer country (Quote Tax Setting, 0 = no tariff), editable per line. Use: import tariff added in Total Price After Taxes and the PDF.',
    remarks: 'Source: sales rep (Quote Line). Use: extra remarks or charges printed on the quote.',
    leadSampling: 'Source: sales rep / planning. Use: lead time for the first sample trial.',
    leadSecondTrial: 'Source: sales rep / planning. Use: lead time for the second sample trial.',
    leadTooling: 'Source: sales rep / planning. Use: lead time to make the commercial tooling.',
    leadFirstProd: 'Source: sales rep / planning. Use: lead time to the first commercial production run.',
    leadStd: 'Source: sales rep / planning. Use: regular production lead time.',
    leadStartsFrom: 'Source: sales rep. Use: event the lead times are counted from (RFQ Acknowledge, Feasibility Study, Drawing Approval, PO Received, Commercialized). Internal reference only - not printed on the quote PDF.'
};

/** Object that backs each scope, so the help can show "Object.Field" for a fast look-up. */
const SCOPE_OBJECT = { quote: 'Quote', line: 'QuoteLineItem', pricing: 'Quote_Line_Pricing__c' };
/** "Object.Field" for a row (empty for calc rows; already-qualified paths like Product2.* / Account.* are kept as-is). */
const fieldRef = (scope, path) => {
    if (!path || scope === 'calc') {
        return '';
    }
    if (path.indexOf('.') !== -1) {
        return path;
    }
    const obj = SCOPE_OBJECT[scope];
    return obj ? `${obj}.${path}` : path;
};
const r = (key, label, source, scope, path, extra = {}) => {
    const ref = fieldRef(scope, path);
    const base = HELP[key] || '';
    // every field's (i) help ends with its Object.Field so users can locate it fast
    const help = ref ? (base ? `${base}  [${ref}]` : `[${ref}]`) : (base || null);
    return { key, label, source, scope, path, ...extra, help };
};

/** Rule: decoration prices are shown only when Decoration Type = Yes (No or blank hides them and counts them as 0). */
const DECO_ON = { key: 'decorationType', value: 'Yes', label: 'Decoration Type = Yes' };
/** Rule: Pallet Charge is shown only when the pallet is charged separately. */
const PALLET_SEPARATE = { key: 'palletMethod', value: 'Separate', label: 'Pallet Pricing Method = Separate' };
const MANUAL_HINT ='(Manual if SAP not available)';
const WEEKS = opts(['1 Week', '2 Weeks', '3 Weeks', '4 Weeks', '5 Weeks', '6 Weeks', '7 Weeks', '8 Weeks', '9 Weeks', '10 Weeks', '11 Weeks', '12 Weeks']);
/** Rule: tooling is captured only when the customer is charged (Amortization Charges = Customer or Both). */
const AMORT_CHARGED = { key: 'devConfig', notIn: ['PGP'], label: 'Amortization Charges = Customer or Both' };
const lead = (key, label, path) => r(key, label, S.USER, 'line', path, { input: 'select', options: WEEKS, placeholder: 'Select...', shared: true });

export const ROWS = [
    // Quote header (Screen 1) and the bar above the tables
    r('quoteNo', 'Quotation No', S.QUOTE, 'quote', 'QuoteNumber'),
    r('status', 'Status', S.QUOTE, 'quote', 'Status'),
    r('currency', 'Currency', S.QUOTE, 'quote', 'CurrencyIsoCode'),
    r('expiry', 'Expiration Date', S.QUOTE, 'quote', 'ExpirationDate', { format: 'date' }),
    r('lineCount', 'Line Items', S.QUOTE, 'quote', 'LineItemCount'),
    r('grandTotal', 'Grand Total', S.QUOTE, 'quote', 'Grand_Total__c', { format: 'currency' }),
    r('shippingFrom', 'Shipping From', S.QUOTE, 'quote', 'Shipping_From__c'),
    r('packaging', 'Packaging', S.QUOTE, 'quote', 'Packaging__c', { input: 'select' }),
    r('pricingMethod', 'Pricing Method', S.QUOTE, 'quote', 'Pricing_Method__c', { input: 'select', options: opts(['Product-Based', 'MOQ-Based']) }),

    // Product information
    r('custPartDesc', 'Customer Part Description', S.CUSTOMER, 'line', 'Customer_Part_Description__c', { shared: true }),
    r('sort', 'Sort', S.USER, 'line', 'Sort__c', { input: 'select', options: opts(['A', 'B', 'C', 'L']), placeholder: '--None--' }),
    r('pgpPartDesc', 'PGP Part Description', S.PRODUCT, 'product', 'Product2.Name'),
    r('materialNo', 'PGP Material Number', S.PRODUCT, 'product', 'Product2.ProductCode'),
    r('drawingNo', 'PGP Drawing Number', S.PRODUCT, 'product', 'Product2.Drawing_No__c'),
    r('neckFinish', 'Neck Finish', S.PRODUCT, 'product', 'Product2.Neck_Finish__c'),
    r('glassType', 'Glass Type', S.PRODUCT, 'product', 'Product2.Glass_Type_2__c'),
    r('glassColour', 'Glass Colour', S.PRODUCT, 'product', 'Product2.Glass_Colour__c'),
    r('weight', 'Weight of Bottle (g)', S.PRODUCT, 'product', 'Product2.Weight__c', { format: 'number' }),
    r('materialCategory', 'Material Category', S.PRODUCT, 'product', 'Product2.Material_Category__c'),
    r('marketSegment', 'Market Segment', S.PRODUCT, 'product', 'Product2.LoB__c'),
    r('firePolish', 'Fire Polish', S.PRODUCT, 'product', 'Product2.Fire_Polish__c'),
    r('pdi', 'PDI', S.PRODUCT, 'product', 'Product2.PDI__c'),

    // Pricing (all prices per 1000 pcs)
    r('refPrice', 'Standard / Budgeted Price', S.SAP, 'line', 'Standard_Price_1000_Pcs__c', { format: 'currency', emphasis: true, hint: '(Material Master)' }),
    r('customerRef', 'Customer Reference Price', S.SAP, 'line', 'Base_Price_PGL__c', { format: 'currency', emphasis: true, hint: '(Price Master)' }),
    r('plainGlass', 'Plain Glass Price', S.SAP, 'line', 'Base_Price_PGL_Quoted__c', { format: 'currency', seedPath: 'Base_Price_PGL__c' }),
    r('moq', 'Minimum Order Qty', S.USER, 'line', 'Quantity', { format: 'number' }),

    // Decoration - prices are hidden (and count as 0) until Decoration Type = Yes
    r('decorationType', 'Decoration Type', S.USER, 'pricing', 'Decoration_Type__c', { input: 'select', options: opts(['Yes', 'No']), placeholder: '--None--', shared: true }),
    r('printing', 'Printing Price', S.USER, 'pricing', 'Printing_Price__c', { format: 'currency', requires: DECO_ON, hint: MANUAL_HINT }),
    r('coating', 'Coating Price', S.USER, 'pricing', 'Coating_Price__c', { format: 'currency', requires: DECO_ON, hint: MANUAL_HINT }),
    r('hfs', 'Hot Foil Stamping', S.USER, 'pricing', 'Hot_Foil_Price__c', { format: 'currency', requires: DECO_ON, hint: MANUAL_HINT }),
    r('metallization', 'Metallization', S.USER, 'pricing', 'Metallization_Price__c', { format: 'currency', requires: DECO_ON, hint: MANUAL_HINT }),
    r('frosting', 'Frosting', S.USER, 'pricing', 'Frosting_Price__c', { format: 'currency', requires: DECO_ON, hint: MANUAL_HINT }),
    r('otherDeco1', 'Other Decoration 1', S.USER, 'pricing', 'Other_Decoration_1__c', { input: 'select', options: opts(DECO_PROCESSES), placeholder: 'Select...', shared: true, requires: DECO_ON }),
    r('otherDeco1Price', 'Other Decoration 1 Price', S.USER, 'pricing', 'Other_Decoration_1_Price__c', { format: 'currency', requires: DECO_ON }),
    r('otherDeco2', 'Other Decoration 2', S.USER, 'pricing', 'Other_Decoration_2__c', { input: 'select', options: opts(DECO_PROCESSES), placeholder: 'Select...', shared: true, requires: DECO_ON }),
    r('otherDeco2Price', 'Other Decoration 2 Price', S.USER, 'pricing', 'Other_Decoration_2_Price__c', { format: 'currency', requires: DECO_ON }),

    // Totals
    r('totalPer1000', 'Total Price', S.FORMULA, 'calc', null, {
        format: 'currency',
        calc: (n) => ['plainGlass', 'printing', 'coating', 'hfs', 'metallization', 'frosting', 'otherDeco1Price', 'otherDeco2Price']
            .reduce((sum, k) => sum + n(k), 0)
    }),
    r('moqTotal', 'Total Price', S.FORMULA, 'calc', null, {
        format: 'currency',
        calc: (n) => n('totalPer1000') + n('packingPallet')
    }),

    // Commercial terms
    r('paymentTerms', 'Payment Terms - Glass', S.CUSTOMER, 'quote', 'Payment_Terms__c', { input: 'select', headerLabel: 'Payment Terms' }),
    r('paymentTermCommercial', 'Payment Term for Commercial Order', S.USER, 'line', 'Payment_Term_Commercial_Order__c', { placeholder: 'e.g. 60 days from LR date', shared: true }),
    r('incoterm', 'Incoterm', S.CUSTOMER, 'quote', 'Inco_Term__c', { input: 'select', hint: '(From Opportunity, editable)' }),
    r('incoLocation', 'Incoterm Location', S.USER, 'quote', 'Inco_Location__c', { placeholder: 'e.g. Mumbai Port' }),

    // Packing & logistics
    r('packingPallet', 'Packing / Palletisation Price', S.USER, 'line', 'Packing_Charges_Quoted__c', { format: 'currency', seedPath: 'Packing_Charges__c' }),
    r('palletType', 'Pallet Type', S.USER, 'line', 'Pallet_Type__c', {
        input: 'select', shared: true,
        // Fallback only - the org picklist values are used when available.
        options: opts(['48 x 40 Standard Pallet', '48 x 40 Block Pallet', '56 x 44 Standard Pallet',
            '1200 x 1000 Plastic Pallet', '1200 x 800 Euro Pallet', '1200 x 800 EPAL Certified Euro Pallet'])
    }),
    // Pallet pricing (UFRS 05-07, 29-Oct-2026): default from the customer Account, editable per line
    r('palletMethod', 'Pallet Pricing Method', S.CUSTOMER, 'quote', 'Account.Pallet_Pricing_Method__c', { hint: '(From Account)' }),
    r('palletCharge', 'Pallet Charge', S.USER, 'line', 'Pallet_Charge__c', { format: 'currency', shared: true, requires: PALLET_SEPARATE }),
    // UFRS-25/33/48: pallet & container data defaulted from the product's Unit of Measure (SAP), not Product2.
    r('palletUom', 'Packing Pallet (SAP)', S.SAP, 'line', 'Pallet_UOM__c', { input: 'select', shared: true, placeholder: 'Select pallet...' }),
    r('qtyPerPallet', 'Qty per Pallet', S.SAP, 'line', 'Qty_Per_Pallet__c', { format: 'number', shared: true, hint: '(from Unit of Measure)' }),
    r('palletsPerFcl', 'No of Pallets in 40 FCL', S.USER, 'line', 'Pallets_Per_Container__c', { format: 'number', shared: true, hint: '(entered by the rep)' }),
    r('qtyPerFcl', 'Qty per 40 FCL', S.FORMULA, 'calc', null, {
        format: 'number',
        calc: (n) => n('qtyPerPallet') * n('palletsPerFcl')
    }),
    r('containersYear', 'Containers per year', S.FORMULA, 'calc', null, {
        format: 'number',
        calc: (n) => { const q = n('qtyPerFcl'); return q ? Math.round((n('annualVolume') / q) * 10) / 10 : 0; }
    }),
    r('palletHeight', 'Pallet height', S.SAP, 'packing', null, { readOnly: true }),
    r('palletWeight', 'Pallet weight', S.SAP, 'packing', null, { readOnly: true }),
    // Annual volume feeds the Containers-per-year formula only; it is not placed in any section.
    r('annualVolume', 'Annual volume', S.CUSTOMER, 'quote', 'Opportunity.Estimated_Annual_Volume__c', { format: 'number' }),
    r('storageCharges', 'Storage Charges', S.USER, 'line', 'Warehousing_Chgs_Quoted__c', { format: 'currency', seedPath: 'Warehousing_Chgs__c' }),

    // Development & tooling
    // Amortization Charges (30-Oct-2026, was Development Charges Configuration): default PGP hides the tooling rows
    r('devConfig', 'Amortization Charges', S.PRODUCT, 'line', 'Development_Charges_Config__c', {
        input: 'select', options: opts(['PGP', 'Customer', 'Both']), defaultValue: 'PGP', shared: true
    }),
    r('decoTooling', 'Deco Tooling', S.USER, 'line', 'Deco_Tooling__c', { format: 'currency', shared: true, requires: AMORT_CHARGED }),
    r('glassTooling', 'Glass Tooling', S.USER, 'line', 'Glass_Tooling__c', { format: 'currency', shared: true, requires: AMORT_CHARGED }),
    r('devPaymentTerm', 'Dev Tool Payment Term', S.USER, 'line', 'Dev_Tool_Payment_Term__c', { shared: true, requires: AMORT_CHARGED }),
    r('totalDev', 'Development Charges', S.FORMULA, 'calc', null, {
        format: 'currency',
        calc: (n) => n('decoTooling') + n('glassTooling')
    }),

    // General terms & lead times
    r('taxPct', 'Tax / VAT / GST (%)', S.CUSTOMER, 'line', 'Tax_Percentage__c', { format: 'number', defaultValue: 18, shared: true, hint: '(Default for customer country, editable)' }),
    r('tariffPct', 'Import Tariff (%)', S.CUSTOMER, 'line', 'Tariff_Percentage__c', { format: 'number', defaultValue: 0, shared: true, hint: '(Default for customer country, editable)' }),
    r('remarks', 'Remarks', S.USER, 'line', 'Additional_Remarks_Charges__c'),
    lead('leadSampling', 'Lead Time - Sampling', 'Lead_Time_Sampling__c'),
    lead('leadSecondTrial', 'Lead Time - 2nd Trial', 'Lead_Time_2nd_Trial__c'),
    lead('leadTooling', 'Lead Time - Commercial Tooling', 'Lead_Time_Commercial_Tooling__c'),
    lead('leadFirstProd', 'Lead Time - First Production', 'Lead_Time_First_Production__c'),
    lead('leadStd', 'STD Lead Time (Regular)', 'Std_Lead_Time__c'),
    // internal reference only, not printed (30-Oct-2026)
    r('leadStartsFrom', 'Lead Time Starts From', S.USER, 'line', 'Lead_Time_Starts_From__c', { input: 'select', options: opts(['RFQ Acknowledge', 'Feasibility Study', 'Drawing Approval', 'PO Received', 'Commercialized']), placeholder: 'Select...', shared: true, hint: '(Internal only)' }),

    r('totalAfterTax', 'Total Price After Taxes', S.FORMULA, 'calc', null, {
        format: 'currency',
        calc: (n) => n('totalPer1000') * (1 + (n('taxPct') + n('tariffPct')) / 100)
    }),
    r('moqAfterTax', 'Total Price After Taxes', S.FORMULA, 'calc', null, {
        format: 'currency',
        calc: (n) => n('moqTotal') * (1 + (n('taxPct') + n('tariffPct')) / 100)
    })
];

export const ROW_INDEX = Object.fromEntries(ROWS.map((row) => [row.key, row]));

/** QuoteLineItem field API name -> line row (used to route SAP popup values to rows). */
export const LINE_ROW_BY_PATH = Object.fromEntries(
    ROWS.filter((row) => row.scope === 'line' && row.path).map((row) => [row.path, row])
);

/** Screen 1 - Quote Details card (Quote record fields). */
export const HEADER_DETAIL_KEYS = ['quoteNo', 'status', 'pricingMethod', 'currency', 'expiry', 'lineCount', 'grandTotal', 'packaging'];

/** Quote.Pricing_Method__c values written by the screen on Save. */
export const PRICING_METHOD_FIELD = 'Pricing_Method__c';
export const PRICING_METHODS = { mp: 'Product-Based', moq: 'MOQ-Based' };

const section = (key, title, keys, extra = {}) => ({ key, title, rowKeys: keys, ...extra });

/** Screen 2 - one column per quote line item (latest wireframe). Sections collapse; Pricing starts open. */
export const PRODUCT_SECTIONS = [
    // Product Information is shown as a pop-up on the product name (PRODUCT_INFO_KEYS); only the editable field stays here
    section('s-pricing', 'Pricing', ['custPartDesc', 'sort', 'refPrice', 'customerRef', 'plainGlass', 'moq'], { expanded: true }),
    section('s-deco', 'Decoration', ['decorationType', 'printing', 'coating', 'hfs', 'metallization', 'frosting', 'otherDeco1', 'otherDeco1Price', 'otherDeco2', 'otherDeco2Price']),
    section('s-total', '', ['totalPer1000']),
    section('s-comm', 'Commercial Terms', ['incoterm']),   // Payment Terms - Glass removed (MOM 14-Oct-2026)
    section('s-pack', 'Packing & Logistics', ['packaging', 'packingPallet', 'palletType', 'palletMethod', 'palletCharge', 'palletUom', 'qtyPerPallet', 'palletsPerFcl', 'qtyPerFcl', 'containersYear', 'palletHeight', 'palletWeight', 'storageCharges']),
    section('s-dev', 'Development & Tooling Charges', ['devConfig', 'decoTooling', 'glassTooling', 'devPaymentTerm']),
    section('s-terms', 'General Terms & Lead Times', ['taxPct', 'tariffPct', 'remarks', 'leadStartsFrom', 'leadSampling', 'leadTooling', 'leadFirstProd', 'leadStd']),
    section('s-after', '', ['totalAfterTax'])
];

/** Screen 4 (MOQ) - the editable row above the MOQ grid; the rest of Product Information is the pop-up on the product name. */
export const MOQ_INFO_SECTIONS = [
    section('m-info', '', ['custPartDesc', 'sort'])
];

/** Read-only product fields shown in the pop-up when hovering the product name (both screens). */
export const PRODUCT_INFO_KEYS = ['custPartDesc', 'materialNo', 'drawingNo', 'neckFinish', 'glassType', 'glassColour', 'weight',
    'materialCategory', 'marketSegment', 'firePolish', 'pdi'];

/** Screen 4 - the single-product table below the MOQ grid. */
export const MOQ_TERMS_SECTIONS = [
    section('m-total', '', ['moqTotal']),
    section('m-comm', 'Commercial Terms', ['paymentTermCommercial', 'incoterm', 'incoLocation']),   // Payment Terms - Glass removed (MOM 14-Oct-2026)
    section('m-pack', 'Packing & Logistics', ['packaging', 'packingPallet', 'palletType', 'palletMethod', 'palletCharge', 'palletUom', 'qtyPerPallet', 'palletsPerFcl', 'qtyPerFcl', 'containersYear', 'palletHeight', 'palletWeight', 'storageCharges']),
    section('m-dev', 'Development & Tooling Charges', ['devConfig', 'decoTooling', 'glassTooling', 'devPaymentTerm']),
    section('m-terms', 'General Terms & Lead Times', ['taxPct', 'tariffPct', 'remarks', 'leadStartsFrom', 'leadSampling', 'leadSecondTrial', 'leadFirstProd', 'leadStd']),
    section('m-after', '', ['moqAfterTax'])
];

/** MOQ screen labels that differ from the Product-Based screen (wireframe wording). */
export const MOQ_LABELS = {
    leadSampling: 'Lead Time for 1st Trial of Samples',
    leadSecondTrial: 'Lead Time for 2nd Trial of Samples',
    leadFirstProd: 'Lead Time for Commercial Production'
};

/**
 * MOQ grid (Screen 4): one row per price component, columns = Standard / Budgeted,
 * Customer Reference, MOQ 1..n. `ref` = SAP referential field shown in the reference column.
 * `deco` rows follow the Decoration Type rule. `span` rows are one select across all columns.
 */
export const MOQ_GRID_ROWS = [
    { key: 'plainGlass', type: 'comp', label: 'Plain Glass Price', ref: 'Base_Price_PGL__c', field: 'Plain_Glass_Price__c' },
    { key: 'decorationType', type: 'span', label: 'Decoration Type' },
    { key: 'glassQty', type: 'qty', label: 'Decoration MOQ', hint: '(Default = MOQ quantity, editable)', deco: true },
    { key: 'coating', type: 'comp', label: 'Coating Price', hint: MANUAL_HINT, deco: true, field: 'Coating_Price__c' },
    { key: 'printing', type: 'comp', label: 'Printing Price', hint: MANUAL_HINT, deco: true, field: 'Printing_Price__c' },
    { key: 'hfs', type: 'comp', label: 'Hot Foil Price', hint: MANUAL_HINT, deco: true, field: 'Hot_Foil_Price__c' },
    { key: 'frosting', type: 'comp', label: 'Frosting Price', hint: MANUAL_HINT, deco: true, field: 'Frosting_Price__c' },
    { key: 'metallization', type: 'comp', label: 'Metallization Price', hint: MANUAL_HINT, deco: true, field: 'Metallization_Price__c' },
    { key: 'otherDeco1', type: 'span', label: 'Other Decoration 1', deco: true },
    { key: 'otherDeco1Price', type: 'comp', label: 'Other Decoration 1 Price', deco: true, field: 'Other_Decoration_1_Price__c' },
    { key: 'otherDeco2', type: 'span', label: 'Other Decoration 2', deco: true },
    { key: 'otherDeco2Price', type: 'comp', label: 'Other Decoration 2 Price', deco: true, field: 'Other_Decoration_2_Price__c' },
    { key: 'packingPallet', type: 'comp', label: 'Packing / Palletisation Price', ref: 'Packing_Charges__c', field: 'Packing_Palletisation_Price__c' },
    { key: 'gridTotal', type: 'total', label: 'Total price incl. glass bottle & decoration' }
];

/** Number of MOQ columns a product starts with (wireframe: MOQ 1-4). */
export const DEFAULT_MOQ_COUNT = 4;

/**
 * Quote Line Pricing (child object, Is_MOQ__c flag): decoration rows (scope 'pricing') use the
 * line's Is_MOQ__c = false record; each MOQ column is an Is_MOQ__c = true record.
 */
export const PRICING_OBJECT = 'Quote_Line_Pricing__c';
/** MOQ-record fields besides the price components (MOQ_GRID_ROWS[].field). */
export const PRICING_MOQ_FIELDS = ['MOQ_Quantity__c', 'MOQ_For_Glass__c', 'Increase_Percent__c', 'Is_Selected__c',
    'Decoration_Type__c', 'Other_Decoration_1__c', 'Other_Decoration_2__c', 'Total_Price__c'];
// ------------------------------------------------------------------ SAP popup

/**
 * SAP Pricing popup (latest wireframe): Component | Standard Price | Customer Reference Price | Your Price.
 * std / ref = SAP fields shown for reference (null = SAP does not return it); row = the row "Your Price" edits.
 */
// `cond` = the SAP condition(s) that feed this row's Standard / Min / Max (from the Material_Pricing_Details
// service); `help` is the (i) shown on the row label. Prices come live from SAP (not stored); only
// "Your Price" is saved, to the field named in `help`. Mapping confirmed 20-Nov-2026 (rest TBD).
export const SAP_POPUP_ROWS = [
    { key: 'plainGlass', label: 'Plain Glass Price', std: 'Standard_Price_1000_Pcs__c', ref: 'Base_Price_PGL__c', cond: 'ZBPR',
      help: 'Plain glass base price — SAP condition ZBPR (Standard + Min/Max band, live from SAP). Your Price saved to Base_Price_PGL_Quoted__c.' },
    { key: 'printing', label: 'Printing Price', cond: 'ZDPC',
      help: 'Printing price — SAP condition ZDPC. Your Price saved to Printing_Price__c.' },
    { key: 'coating', label: 'Coating Price', cond: 'ZDCS',
      help: 'Coating price — SAP condition ZDCS. Your Price saved to Coating_Price__c.' },
    { key: 'hfs', label: 'Hot Foil Stamping', cond: 'ZHFS',
      help: 'Hot foil stamping — SAP condition ZHFS. Your Price saved to Hot_Foil_Price__c.' },
    { key: 'metallization', label: 'Metallization', cond: 'ZMAT',
      help: 'Metallization — SAP condition ZMAT. Your Price saved to Metallization_Price__c.' },
    { key: 'frosting', label: 'Frosting', cond: 'ZRFC',
      help: 'Frosting — SAP condition ZRFC. Your Price saved to Frosting_Price__c.' },
    { key: 'packingPallet', label: 'Packing / Palletisation Price', ref: 'Packing_Charges__c', cond: 'ZPAC/ZPAL',
      help: 'Packing / palletisation — SAP conditions ZPAC (packing) + ZPAL (pallet), summed. Your Price saved to Packing_Charges_Quoted__c.' }
];

/** QuoteLineItem time stamp of the last SAP price response (QuotePriceResponseHandler; field pending). */
export const SAP_SYNC_FIELD = 'Last_SAP_Sync__c';
// ------------------------------------------------------------------ helpers

/** Field lists to request from Apex (computed once per page load by the caller). */
export function collectFieldPaths() {
    const quoteFields = new Set(QUOTE_LOGIC_FIELDS);
    const lineFields = new Set(['Is_Primary__c', 'LineNumber', 'PricebookEntry.IsActive', SAP_SYNC_FIELD]);
    const pricingFields = new Set(PRICING_MOQ_FIELDS);
    const targets = { quote: quoteFields, pricing: pricingFields };
    ROWS.forEach((row) => {
        // 'packing' rows (pallet height/weight) come from ConfigData.packing, not a QuoteLineItem field.
        if (!row.path || row.scope === 'calc' || row.scope === 'packing') {
            return;
        }
        const target = targets[row.scope] || lineFields;
        target.add(row.path);
        if (row.fallbackPath) {
            target.add(row.fallbackPath);
        }
        if (row.seedPath) {
            lineFields.add(row.seedPath);
        }
    });
    MOQ_GRID_ROWS.forEach((g) => {
        if (g.field) {
            pricingFields.add(g.field);
        }
        if (g.ref) {
            lineFields.add(g.ref);
        }
    });
    SAP_POPUP_ROWS.forEach((r) => {
        [r.std, r.ref].filter((f) => !!f).forEach((f) => lineFields.add(f));
    });
    return { quoteFields: [...quoteFields], lineFields: [...lineFields], pricingFields: [...pricingFields] };
}