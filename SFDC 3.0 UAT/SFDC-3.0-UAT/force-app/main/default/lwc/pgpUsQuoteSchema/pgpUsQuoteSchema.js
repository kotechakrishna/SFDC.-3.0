/**
 * [NEW - Configure Quote][USA] Single source of truth for the US / Canada quote screen
 * (c/pgpUsQuote), the way c/pgpQuoteConfigSchema is for the India screens.
 *
 * Row:
 *   key, label, source (CUSTOMER|SAP|FORMULA|USER|PRODUCT)
 *   scope   'quote' | 'line' | 'product' | 'competitor' | 'calc'
 *   path    field API name within that scope (quote paths may be one relationship hop)
 *   create  TRUE = field does NOT exist yet -> amber "to create" control
 *   control 'read' (plain text) | 'text' | 'select' | 'date' | 'textarea' | 'calc'
 *   placeholder  grey hint inside an empty input (plain words only - never "[token]" text)
 *   lock    TRUE = segment-head-only edit (shows a lock glyph)
 *   help    tooltip text (shows an (i)) - business wording only, no API names / ticket numbers
 *   ref     "Object.Field" for the docs (never shown on screen; 04-Dec-2026 UAT cleanup)
 *   fmt     'date' etc. (display formatting of bound values)
 *
 * Empty values always show a dash "—" (04-Dec-2026 UAT cleanup).
 */

/** Object that backs each scope, so the docs can show "Object.Field". */
const SCOPE_OBJECT = { quote: 'Quote', line: 'QuoteLineItem', product: 'Product2' };
/** "Object.Field" for a row (empty for calc / competitor; already-qualified paths kept as-is). */
const fieldRef = (scope, path) => {
    if (!path || scope === 'calc' || scope === 'competitor') {
        return '';
    }
    if (path.indexOf('.') !== -1) {
        return path;
    }
    const obj = SCOPE_OBJECT[scope];
    return obj ? `${obj}.${path}` : path;
};
const r = (key, label, source, o = {}) => {
    const scope = o.scope || 'quote';
    const path = o.path || null;
    return {
        key,
        label,
        source,
        scope,
        path,
        create: o.create === true,
        control: o.control || (o.scope === 'calc' ? 'calc' : 'read'),
        placeholder: o.placeholder || '',
        lock: o.lock === true,
        help: o.help || null,
        ref: fieldRef(scope, path),
        fmt: o.fmt || 'text',
        span: o.span === true,
        dtype: o.dtype || 'text'
    };
};

export const US_REGIONS = ['US', 'Canada'];

/** How the cards are laid out, row by row (each inner array = one row of cards). */
export const US_LAYOUT = [
    ['customer', 'quote', 'shipping'],
    ['glass'],
    ['moqs', 'packing'],
    ['costs', 'competitor'],
    ['remarks']
];

export const US_SECTIONS = [
    {
        key: 'customer',
        title: 'Customer information',
        note: 'from the sold-to',
        rows: [
            r('custNo', 'Customer #', 'CUSTOMER', { path: 'Sold_to__c', help: 'Prospect number until the customer is set up in SAP, then the SAP customer number.' }),
            // customer name is shown in the page header only (04-Dec-2026 UAT cleanup)
            r('contact', 'Customer contact', 'CUSTOMER', { path: 'ContactId', control: 'select', help: 'Pick from the contacts on the opportunity. Required before submitting.' }),
            r('segment', 'Market segment', 'CUSTOMER', { path: 'Market_Segment__c', control: 'select', lock: true }),
            r('division', 'Division', 'CUSTOMER', { path: 'LoB__c', control: 'select', lock: true }),
            r('salesOrg', 'Sales org', 'CUSTOMER', { path: 'Sales_Org_US__c', control: 'text', lock: true }),
            r('distChannel', 'Dist. channel', 'CUSTOMER', { path: 'Distribution_Channel_US__c', control: 'text', lock: true }),
            r('paymentTerms', 'Payment terms', 'CUSTOMER', { path: 'Payment_Terms__c' }),
            r('currency', 'Currency', 'CUSTOMER', { path: 'CurrencyIsoCode' })
        ]
    },
    {
        key: 'quote',
        title: 'Quote information',
        note: 'who and when',
        rows: [
            r('quoteNo', 'Quote no.', 'FORMULA', { path: 'QuoteNumber' }),
            r('oppNo', 'Opportunity no.', 'FORMULA', { path: 'Opportunity.Name' }),
            r('sapRfq', 'SAP RFQ #', 'SAP', { path: 'Opportunity.SAP_RFQ_Number__c' }),
            // status is shown in the page header only (04-Dec-2026 UAT cleanup)
            r('dateEntered', 'Date entered', 'FORMULA', { path: 'CreatedDate', fmt: 'date' }),
            r('validUntil', 'Quote valid until', 'FORMULA', { path: 'ExpirationDate', fmt: 'date', help: 'Last date the customer can accept this quote.' }),
            r('dateDesired', 'Date desired', 'USER', { path: 'Date_Desired__c', control: 'text', dtype: 'date', placeholder: 'YYYY-MM-DD' }),
            r('priorQuote', 'Prior quote #', 'USER', { path: 'Previous_Quote__c', control: 'select', help: 'The earlier quote this one replaces, if any.' }),
            r('enteredBy', 'Entered by', 'FORMULA', { path: 'CreatedBy.Name' }),
            r('salesperson', 'Salesperson', 'FORMULA', { path: 'Owner.Name' }),
            r('csr', 'CSR', 'CUSTOMER', { path: 'CSR_US__c', control: 'text', lock: true }),
            r('segmentHead', 'Segment head', 'FORMULA', { path: 'LOB_Approver_1__r.Name', help: 'Approves this quote.' }),
            r('aql', 'AQL', 'USER', { path: 'AQL__c', control: 'select', dtype: 'picklist', help: 'Whose quality standard applies: PGP or the customer’s. Defaults from the account. If Customer, the customer’s AQL document is attached when you submit.' })
        ]
    },
    {
        key: 'shipping',
        title: 'Shipping details',
        note: 'where from, where to',
        rows: [
            r('plant', 'Plant of mfg.', 'SAP', { scope: 'line', path: 'Plant__c', control: 'select' }),
            r('shipFrom', 'Shipping from', 'USER', { path: 'Shipping_From__c', control: 'select' }),
            r('inco', 'INCO terms', 'USER', { path: 'Inco_Term__c', control: 'select' }),
            r('storageTerms', 'Storage terms', 'CUSTOMER', { path: 'Storage_Terms__c' }),
            r('incoLocation', 'Incoterm location', 'USER', { path: 'Inco_Location__c', control: 'read', help: 'Set automatically from the customer’s sales area.' }),
            r('incoLocationId', 'Incoterm loc. ID', 'USER', { path: 'Inco_Terms_Location_ID__c', control: 'read', help: 'Set automatically from the customer’s sales area.' }),
            r('shipTo', 'Ship-to address', 'CUSTOMER', { path: 'Account_Ship_to_Address__c', control: 'read', span: true })
        ]
    },
    {
        key: 'glass',
        title: 'Glass / mold information',
        note: 'RFQ sheet order',
        rows: [
            r('material', 'Material #', 'SAP', { scope: 'product', path: 'ProductCode', control: 'read', help: 'The material on this quote. Hover the product name above for its specification.' }),
            r('refMaterial', 'Ref. material #', 'SAP', { scope: 'line', path: 'Ref_Material_Number__c', control: 'text' }),
            r('itemDesc', 'Item description', 'CUSTOMER', { scope: 'product', path: 'Name', control: 'read', span: true }),
            r('shelfStock', 'Run w/ shelf stock', 'USER', { path: 'Run_With_Shelf_Stock__c', control: 'text', dtype: 'checkbox' }),
            r('priceChange', 'Price change', 'USER', { path: 'Price_Change__c', control: 'text', dtype: 'checkbox' }),
            r('annualQty', 'Annual qty', 'USER', { path: 'Annual_Quantity__c', control: 'text', fmt: 'number', help: 'Expected yearly volume. Comes from the opportunity; changes here update the opportunity when you save.' }),
            r('targetPrice', 'Target price /M', 'USER', { path: 'Target_Price__c', control: 'text', fmt: 'currency', help: 'The customer’s target price per 1,000.' }),
            r('packaging', 'Packaging', 'USER', { path: 'Packaging__c', control: 'select' }),
            r('cartonArtwork', 'Carton artwork', 'USER', { scope: 'line', path: 'Carton_Artwork__c', control: 'select' }),
            r('palletType', 'Pallet type', 'USER', { scope: 'line', path: 'Pallet_Type__c', control: 'select' }),
            r('palletCharge', 'Pallet charge', 'USER', { scope: 'line', path: 'Pallet_Pricing_Method__c', control: 'select' }),
            r('custPartNo', 'Customer part #', 'USER', { scope: 'line', path: 'Customer_Part_Number__c', control: 'text' })
        ]
    },
    {
        key: 'moqs',
        title: 'MOQs & prices',
        note: 'up to 5 MOQs · per 1,000 pcs',
        type: 'grid',
        columns: [
            { key: 'tier', label: 'Tier' },
            { key: 'moq', label: 'MOQ (pcs)' },
            { key: 'pallets', label: 'Pallets / release', help: 'The MOQ is rounded up to full pallets.' },
            { key: 'containers', label: 'Containers' },
            { key: 'quoted', label: 'Quoted / M' },
            { key: 'incl', label: 'Incl. tariff / M', help: 'Quoted price per 1,000 including the import tariff.' },
            { key: 'perTon', label: 'Price / ton', help: 'Quoted price converted to price per metric ton of glass.' }
        ],
        moqHint: 'e.g. 25,000',
        priceHint: '$ per 1,000',
        footnote: 'MOQ is rounded up to full pallets.'
    },
    {
        key: 'packing',
        title: 'Packing & containers',
        note: 'per material · inputs feed the container math below them',
        rows: [
            r('palletUom', 'Pallet (SAP)', 'SAP', { scope: 'line', path: 'Pallet_UOM__c', control: 'select', help: 'Pallet options for this material. Choosing one fills Qty / pallet and Pallet height.' }),
            r('qtyPerPallet', 'Qty / pallet', 'USER', { scope: 'line', path: 'Qty_Per_Pallet__c', control: 'text', fmt: 'number', help: 'Pieces per pallet. Used for pallets per release and container quantities.' }),
            r('qtyPerContainer', 'Qty / container', 'FORMULA', { scope: 'calc', help: 'Pieces per container (Qty / pallet × Pallets / container).' }),
            r('palletsPerContainer', 'Pallets / container', 'USER', { scope: 'line', path: 'Pallets_Per_Container__c', control: 'text', fmt: 'number', help: 'How many pallets fit in one container.' }),
            r('containersYear', 'Containers / year', 'FORMULA', { scope: 'calc', help: 'Annual qty divided by Qty / container.' }),
            r('piecesPerPack', 'Pieces / pack', 'USER', { scope: 'line', path: 'Pieces_Per_Pack__c', control: 'text', fmt: 'number', help: 'Pieces in one pack or carton.' }),
            r('palletHeight', 'Pallet height (in)', 'USER', { scope: 'line', path: 'Pallet_Height_In__c', control: 'text', fmt: 'number' }),
            r('palletWeight', 'Pallet weight', 'SAP', { scope: 'calc', help: 'Gross weight of the selected pallet.' })
        ]
    },
    {
        key: 'costs',
        title: 'Costs',
        note: 'pallet · tariff · freight · tooling',
        rows: [
            r('palletPrice', 'Pallet price', 'SAP', { scope: 'line', path: 'Pallet_Charges__c', control: 'text', fmt: 'currency' }),
            r('tariffRecovery', 'Tariff recovery', 'USER', { scope: 'line', path: 'Tariff_Recovery__c', control: 'select' }),
            r('tariffMode', 'Tariff entry', 'USER', { scope: 'line', path: 'Tariff_Entry_Mode__c', control: 'select', help: 'Enter the tariff as a percent of the glass price or as $ per 1,000 – the other is calculated.' }),
            r('tariffPct', 'Tariff %', 'USER', { scope: 'line', path: 'Tariff_Percentage__c', control: 'text', fmt: 'number' }),
            r('tariffValue', 'Tariff $ / M', 'USER', { scope: 'line', path: 'Tariff_Value_Per_M__c', control: 'text', fmt: 'currency' }),
            r('tariffOther', 'Tariff (calc.)', 'FORMULA', { scope: 'calc', help: 'The tariff in the other unit, based on the first MOQ price.' }),
            r('freightContainer', 'Freight / container', 'USER', { scope: 'line', path: 'Freight_Per_Container__c', control: 'text', fmt: 'currency' }),
            r('weightedAvgM', 'Weighted avg /M', 'SAP', { scope: 'line', path: 'Cost_Price_Per_1000_Pieces__c', help: 'Internal cost. Not printed on the quote.' }),
            r('toolingCost', 'Tooling cost', 'USER', { scope: 'line', path: 'Glass_Tooling__c', control: 'text', fmt: 'currency' }),
            r('deliveredM', 'Delivered /M', 'FORMULA', { scope: 'calc', help: 'First MOQ price plus freight per 1,000.' })
        ]
    },
    {
        key: 'competitor',
        title: 'Competitor & validity',
        note: 'not on the RFQ sheet',
        rows: [
            // 04-Dec-2026 UAT: competitor saves with the main Save; "New competitor" when the opportunity has none
            r('competitor', 'Competitor', 'CUSTOMER', { scope: 'competitor', path: 'name', span: true }),
            r('originCountry', 'Country of origin', 'FORMULA', { scope: 'competitor', path: 'origin' }),
            r('landedM', 'Landed price /M', 'FORMULA', { scope: 'calc', help: 'Customer target price plus tariff and freight per 1,000.' }),
            r('priceValidFrom', 'Price valid from', 'USER', { path: 'Price_Valid_From__c', control: 'select', dtype: 'picklist', help: 'The event the quoted prices start from.' }),
            r('priceValidTo', 'Prices held until', 'FORMULA', { path: 'ExpirationDate', fmt: 'date', help: 'Last date the quoted prices are held. Follows the quote expiry date.' })
        ]
    },
    {
        key: 'remarks',
        title: 'Remarks & terms',
        note: 'printed on the quote PDF',
        wide: true,
        rows: [
            r('specialConditions', 'Special conditions', 'USER', { path: 'Special_Conditions__c', control: 'textarea', placeholder: 'One-time exceptions or special conditions' }),
            r('tcTemplate', 'T&C template', 'FORMULA', { help: 'Terms for the quote’s country.' }),
            r('autoRemarks', 'Automatic remarks', 'FORMULA', { scope: 'calc', span: true }),
            r('additionalRemarks', 'Additional remarks', 'USER', { path: 'Description', control: 'textarea' }),
            r('deliveryTerms', 'Delivery terms', 'FORMULA', { scope: 'calc', span: true })
        ]
    }
];

/** Quote-level paths bound now (scope 'quote', real field) — the page reads exactly these. */
export const US_QUOTE_FIELDS = Array.from(
    new Set(
        US_SECTIONS.flatMap((s) => s.rows || [])
            .filter((row) => row.scope === 'quote' && row.path && !row.create)
            .map((row) => `Quote.${row.path}`)
    )
);

/** Rows that still need a brand-new field (for the metadata doc / later creation). */
export const US_FIELDS_TO_CREATE = US_SECTIONS.flatMap((s) =>
    (s.rows || []).filter((row) => row.create).map((row) => ({ section: s.title, key: row.key, label: row.label, scope: row.scope }))
);

/** Editable line (QuoteLineItem) rows -> { key: fieldApiName } for the save handler. */
export const US_LINE_SAVABLE = Object.fromEntries(
    US_SECTIONS.flatMap((s) => s.rows || [])
        .filter((row) => row.scope === 'line' && row.path && !row.create && row.control !== 'read' && row.control !== 'calc')
        .map((row) => [row.key, row.path])
);