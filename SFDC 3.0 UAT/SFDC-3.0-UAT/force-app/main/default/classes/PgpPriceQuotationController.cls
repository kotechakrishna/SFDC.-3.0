/**
 * Controller for the pgpPriceQuotation LWC ("Create Price Quotation" action on Quote).
 *
 * The layout follows Quote.Pricing_Method__c (set by the Configure Quote screen on Save):
 *  - MOQ-Based     -> per product: spec table, MOQ tier table (one column per
 *                     Quote_Line_Pricing__c record with Is_MOQ__c = true, ordered by
 *                     MOQ_Number__c), selected tier + commercial terms, pallet / tooling / lead times.
 *  - Product-Based -> one "Line Item N" block per QuoteLineItem: spec rows, price build-up
 *                     (plain glass from the line, decoration from its Is_MOQ__c = false record),
 *                     total per 1,000 pcs, packing / tooling / terms.
 * A blank Pricing_Method__c falls back to MOQ-Based when MOQ records exist.
 *
 * ============================================================================
 *  FIELD MAP - edit the lists below to add / remove / relabel PDF fields
 * ============================================================================
 *  Each entry is fd(label, api, fallback[, format]).
 *   api  null            -> always shows the fallback
 *   api  'A|B'           -> first non-blank of A, then B
 *   api  'QLP.Field__c'  -> the line's Quote_Line_Pricing__c record (selected MOQ tier, or
 *                           the decoration record for Product-Based)
 *   api  'CALC.key'      -> a value worked out in buildLineContext()
 *   anything else        -> a QuoteLineItem field (or Quote field in the header), relationship
 *                           paths allowed (Product2.Name, Quote.Payment_Terms__c)
 *  A field that does not exist / is not readable degrades to the fallback.
 * ============================================================================
 */
public with sharing class PgpPriceQuotationController {

    // ---------------------------------------------------------------- config

    /** Format hints understood by formatValue(). */
    private static final String FMT_CURRENCY = 'currency'; // 12,34,567.89 (Indian grouping)
    private static final String FMT_NUMBER   = 'number';   // 1,23,456
    private static final String FMT_DATE     = 'date';     // 19-Feb-2026
    private static final String FMT_DATETIME = 'datetime'; // 19-Feb-2026, 10:24 AM

    public static final String METHOD_FIELD   = 'Pricing_Method__c';
    public static final String METHOD_MOQ     = 'MOQ-Based';
    public static final String METHOD_PRODUCT = 'Product-Based';

    private static final String PRICING_OBJECT = 'Quote_Line_Pricing__c';
    private static final String PREFIX_QLP  = 'QLP.';
    private static final String PREFIX_CALC = 'CALC.';
    /** Decoration Type value meaning 'no decoration' (also used when it is blank). */
    private static final String NO_DECORATION = 'No';

    public class FieldDef {
        public String label;
        public String api;
        public String fallback;
        public String fmt;
        /** Leave the row out of the PDF when the value is blank or zero (MOM: show only when entered). */
        public Boolean skipIfBlank = false;
        /** Leave the row out when the line has no development / tooling charge. */
        public Boolean onlyWithTooling = false;
    }

    private static FieldDef fd(String label, String api, String fallback) {
        return fd(label, api, fallback, null);
    }

    private static FieldDef fd(String label, String api, String fallback, String fmt) {
        FieldDef f = new FieldDef();
        f.label    = label;
        f.api      = api;
        f.fallback = fallback;
        f.fmt      = fmt;
        return f;
    }

    /** Marks a row as shown only when a value is entered. */
    private static FieldDef opt(FieldDef f) {
        f.skipIfBlank = true;
        return f;
    }

    /** Marks a row as shown only when the line has a tooling charge. */
    private static FieldDef withTooling(FieldDef f) {
        f.onlyWithTooling = true;
        return opt(f);
    }

    /** Quotation header grid (Quote fields) - three cells per row; the last row depends on the layout. */
    private static final List<List<FieldDef>> HEADER_ROWS = new List<List<FieldDef>>{
        new List<FieldDef>{
            fd('Customer Number',        'Account.AccountNumber',         '-'),
            fd('Quotation Number (SAP)', 'Opportunity.SAP_RFQ_Number__c', '-'),
            fd('Quotation Number (CRM)', 'QuoteNumber',                   '-')
        },
        new List<FieldDef>{
            fd('Quotation Date',        'CreatedDate',    '-', FMT_DATE),
            fd('Prior Quotation #',     'Previous_Quote__r.QuoteNumber', 'NA'),
            fd('Validity of Quotation', 'ExpirationDate', '30 days from quotation date', FMT_DATE)
        },
        new List<FieldDef>{
            fd('Customer Name',    'Account.Name',       '-'),
            fd('Customer Address', 'Account_Address__c', '-'),
            fd('Kind Attention',   'Contact.Name',       '-')
        },
        new List<FieldDef>{
            fd('Customer GST No.', 'Customer_GST_No__c', '-'),
            fd('Customer VAT ID',  'Customer_VAT_ID__c', '-'),
            fd('VAT Exempt',       'VAT_Exempt__c',      '-')
        },
        new List<FieldDef>{
            fd('Sold-To Party',    'Sold_to__c',                 '-'),
            fd('Ship-To Party',    'Ship_To_Party__r.Name',      '-'),
            fd('Delivery Address', 'Account_Ship_to_Address__c', '-')
        },
        new List<FieldDef>{
            fd('Sales Organisation',     'Sales_Org__c',     '-'),
            fd('Division',               'Division__c',      '-'),
            fd('Plant of Manufacturing', 'Shipping_From__c', '-')
        },
        new List<FieldDef>{
            fd('Currency',          'CurrencyIsoCode',  'INR'),
            fd('Incoterm',          'Inco_Term__c',     '-'),
            fd('Incoterm Location', 'Inco_Location__c', '-')
        }
    };

    /** Product specification - both layouts (label/value pairs, two pairs per row). */
    private static final List<FieldDef> SPEC_FIELDS = new List<FieldDef>{
        fd('PGP Part Description',      'Product2.Name',                              '-'),
        fd('Customer Part Description', 'Customer_Part_Description__c|Description',   '-'),
        fd('Sort',                      'Sort__c',                                    '-'),
        fd('PGP Material Number',       'Product2.ProductCode',                       '-'),
        fd('PGP Drawing Number',        'Product2.Drawing_No__c|Product2.ProductCode','-'),
        fd('Neck Finish',               'Product2.Neck_Finish__c',                    '-'),
        fd('Glass Type',                'Product2.Glass_Type_2__c',                   '-'),
        fd('Glass Colour',              'Product2.Glass_Colour__c',                   '-'),
        fd('Weight of Bottle (g)',      'Product2.Weight__c',                         '-'),
        fd('Material Category',         'Product2.Material_Category__c',              '-'),
        fd('Market Segment',            'Product2.LoB__c',                            '-'),
        fd('Fire Polish Required',      'Product2.Fire_Polish__c',                    '-'),
        fd('PDI Required',              'Product2.PDI__c',                            '-'),
        fd('Decoration Required',       'CALC.decoRequired',                          'No')
    };
    /** Last spec cell per layout. */
    private static final FieldDef SPEC_LAST_MOQ     = fd('Unit Price Basis', null, 'Per 1,000 pieces');
    private static final FieldDef SPEC_LAST_PRODUCT = fd('Minimum Order Quantity (pcs)', 'Quantity', '-', FMT_NUMBER);

    /** Product-Based: rows under "Total Price per 1,000 pieces". */
    private static final List<FieldDef> PRODUCT_TERMS = new List<FieldDef>{
        fd('Packaging',                         'Quote.Packaging__c',                            '-'),
        fd('Pallet Type',                       'Pallet_Type__c',                                '-'),
        fd('Pallet Pricing',                    'CALC.palletMethod',                             '-'),
        opt(fd('Pallet Charge',                 'CALC.palletCharge',                             '0.00', FMT_CURRENCY)),
        fd('Packing / Palletisation Price',     'Packing_Charges_Quoted__c|Packing_Charges__c',  '0.00', FMT_CURRENCY),
        fd('Storage Charges',                   'Warehousing_Chgs_Quoted__c|Warehousing_Chgs__c','0.00', FMT_CURRENCY),
        // UFRS-25/33/48: qty-per-pallet & pallets-per-FCL now come from the line (Unit of Measure), not Product2.
        fd('Quantity per Pallet (pcs)',         'Qty_Per_Pallet__c',                             '-', FMT_NUMBER),
        fd('Pallets per 40\' FCL',              'Pallets_Per_Container__c',                      '-', FMT_NUMBER),
        fd('Quantity per 40\' FCL (pcs)',       'CALC.qtyPerFcl',                                '-', FMT_NUMBER),
        opt(fd('Deco Tooling Charge',               'Deco_Tooling__c',                               '0.00', FMT_CURRENCY)),
        opt(fd('Total Development Charge',          'CALC.totalDev',                                 '0.00', FMT_CURRENCY)),
        withTooling(fd('Development Charge Payment Term',   'Dev_Tool_Payment_Term__c',                      '-')),
        fd('Total Qty Price',                   'CALC.lineValue',                                '0.00', FMT_CURRENCY),
        fd('Tax Percentage',                    'CALC.taxLabel',                                 '-'),
        opt(fd('Import Tariff',                 'CALC.tariffLabel',                              '-')),
        fd('Storage Terms',                     'Quote.Storage_Terms_SAP__c|Quote.Storage_Terms__c', '-'),
        // lead times are internal only and not printed (30-Oct-2026)
        fd('Remarks',                           'Additional_Remarks_Charges__c',                 '-')
    };

    /** MOQ-Based: "Selected MOQ Tier & Commercial Terms" (under the highlighted selected-tier row). */
    private static final List<FieldDef> MOQ_COMMERCIAL = new List<FieldDef>{
        fd('Minimum Order Quantity',              'CALC.moqGlass',   '-', FMT_NUMBER),
        fd('Decoration MOQ',                      'CALC.moqDeco',    'NA', FMT_NUMBER),
        fd('Quoted Quantity (pcs)',               'Quantity',        '-', FMT_NUMBER),
        fd('Total Qty Price',                     'CALC.lineValue',  '0.00', FMT_CURRENCY),
        fd('Packaging',                           'Quote.Packaging__c', '-'),
        fd('Packing / Palletisation (per 1,000)', 'QLP.Packing_Palletisation_Price__c', '0.00', FMT_CURRENCY),
        fd('Tax Percentage',                      'CALC.taxLabel',   '-'),
        opt(fd('Import Tariff',                   'CALC.tariffLabel', '-')),
        fd('Storage Terms',                       'Quote.Storage_Terms_SAP__c|Quote.Storage_Terms__c', '-'),
        fd('Storage Charges',                     'Warehousing_Chgs_Quoted__c|Warehousing_Chgs__c', '0.00', FMT_CURRENCY)
    };

    /** MOQ-Based: "Pallet Configuration & Tooling". */
    private static final List<FieldDef> MOQ_LOGISTICS = new List<FieldDef>{
        // UFRS-25/33/48: qty-per-pallet & pallets-per-FCL now come from the line (Unit of Measure).
        fd('Quantity per Pallet (pcs)',           'Qty_Per_Pallet__c',                 '-', FMT_NUMBER),
        fd('Pallet Size',                         'Pallet_Type__c',                    '-'),
        fd('Pallet Pricing',                      'CALC.palletMethod',                 '-'),
        opt(fd('Pallet Charge',                   'CALC.palletCharge',                 '0.00', FMT_CURRENCY)),
        fd('Pallets per 40\' FCL',                'Pallets_Per_Container__c',          '-', FMT_NUMBER),
        fd('Quantity per 40\' FCL (pcs)',         'CALC.qtyPerFcl',                    '-', FMT_NUMBER),
        opt(fd('Deco Tooling Cost',                   'Deco_Tooling__c',                   '0.00', FMT_CURRENCY)),
        opt(fd('Glass Tooling Cost',                  'Glass_Tooling__c',                  '0.00', FMT_CURRENCY)),
        withTooling(fd('Payment Term (Tooling)',              'Dev_Tool_Payment_Term__c',          '-')),
        fd('Remarks',                             'Additional_Remarks_Charges__c',     '-')
    };

    /** Decoration price components on Quote_Line_Pricing__c: label, price field, optional name field. */
    private static final List<List<String>> DECO_COMPONENTS = new List<List<String>>{
        new List<String>{ 'Printing Price',          'Printing_Price__c',           null },
        new List<String>{ 'Coating Price',           'Coating_Price__c',            null },
        new List<String>{ 'Hot Foil Stamping Price', 'Hot_Foil_Price__c',           null },
        new List<String>{ 'Metallization Price',     'Metallization_Price__c',      null },
        new List<String>{ 'Frosting Price',          'Frosting_Price__c',           null },
        new List<String>{ 'Other Decoration 1 Price','Other_Decoration_1_Price__c', 'Other_Decoration_1__c' },
        new List<String>{ 'Other Decoration 2 Price','Other_Decoration_2_Price__c', 'Other_Decoration_2__c' }
    };

    /** QuoteLineItem fields the calculations always need. */
    private static final Set<String> LINE_BASE_FIELDS = new Set<String>{
        'Id', 'Quantity', 'UnitPrice', 'TotalPrice', 'LineNumber', 'Product2.Name',
        'Standard_Price_1000_Pcs__c', 'Base_Price_PGL_Quoted__c', 'Base_Price_PGL__c',
        'Deco_Tooling__c', 'Glass_Tooling__c', 'Tax_Percentage__c', 'Tariff_Percentage__c', 'Tariff_Recovery__c', 'Last_SAP_Sync__c',
        // UFRS-25/33/48: pallet qty & pallets-per-container on the line (from Unit of Measure)
        'Qty_Per_Pallet__c', 'Pallets_Per_Container__c',
        // pallet pricing (UFRS 05-07, 29-Oct-2026): method from the customer Account, charge from the line
        'Pallet_Charge__c',
        // Amortization Charges (30-Oct-2026): PGP = development cost is in the price, no tooling charged
        'Development_Charges_Config__c'
    };

    /** Quote_Line_Pricing__c fields (price components are added from DECO_COMPONENTS). */
    private static final Set<String> PRICING_BASE_FIELDS = new Set<String>{
        'Id', 'Quote_Line_Item__c', 'Is_MOQ__c', 'MOQ_Number__c', 'MOQ_Quantity__c', 'MOQ_For_Glass__c',
        'Is_Selected__c', 'Decoration_Type__c', 'Total_Price__c', 'Plain_Glass_Price__c',
        'Packing_Palletisation_Price__c'
    };

    private static final String LI_NAME_FALLBACK = 'Product';

    // --------------------------------------------------------------- wrappers

    public class Cell {
        @AuraEnabled public String label { get; set; }
        @AuraEnabled public String value { get; set; }
        public Cell(String label, String value) {
            this.label = label;
            this.value = value;
        }
    }

    /** One row of the MOQ tier table: a price component across the MOQ columns. */
    public class TierRow {
        @AuraEnabled public String label { get; set; }
        @AuraEnabled public List<String> values { get; set; }
        @AuraEnabled public Boolean highlight { get; set; }
        public TierRow(String label, List<String> values, Boolean highlight) {
            this.label     = label;
            this.values    = values;
            this.highlight = highlight;
        }
    }

    public class LineBlock {
        @AuraEnabled public String title { get; set; }
        @AuraEnabled public List<List<Cell>> specRows  { get; set; }
        /** Product-Based price build-up (above the total). */
        @AuraEnabled public List<List<Cell>> priceRows { get; set; }
        /** Product-Based rows below the total. */
        @AuraEnabled public List<List<Cell>> termRows  { get; set; }
        @AuraEnabled public String totalPrice { get; set; }
        @AuraEnabled public String quantity   { get; set; }
        @AuraEnabled public String tooling    { get; set; }
        @AuraEnabled public String lineValue  { get; set; }

        // MOQ-Based
        @AuraEnabled public Boolean hasTiers { get; set; }
        @AuraEnabled public List<String>  tierHeaders { get; set; }
        @AuraEnabled public List<TierRow> tierRows    { get; set; }
        /** 0-based column of the selected tier, -1 when none. */
        @AuraEnabled public Integer selectedIndex { get; set; }
        @AuraEnabled public String selectedTierLabel { get; set; }
        @AuraEnabled public List<List<Cell>> commercialRows { get; set; }
        @AuraEnabled public List<List<Cell>> logisticsRows  { get; set; }
    }

    public class Quotation {
        @AuraEnabled public Boolean isMoq { get; set; }
        @AuraEnabled public String pricingMethod { get; set; }
        @AuraEnabled public String subtitle { get; set; }
        @AuraEnabled public String customerName { get; set; }
        @AuraEnabled public String footerText { get; set; }
        @AuraEnabled public List<List<Cell>> headerRows { get; set; }
        @AuraEnabled public List<LineBlock>  lines      { get; set; }
        /** Absolute URL of the PGP_logo static resource, or null. */
        @AuraEnabled public String logoUrl  { get; set; }
        @AuraEnabled public String totalQuantity { get; set; }
        @AuraEnabled public String toolingTotal  { get; set; }
        /** False when no line has a development / tooling charge: the PDF hides the tooling column and total. */
        @AuraEnabled public Boolean hasTooling   { get; set; }
        @AuraEnabled public String goodsValue    { get; set; }
        @AuraEnabled public String netBeforeTax  { get; set; }
        @AuraEnabled public String gstLabel      { get; set; }
        @AuraEnabled public String gstAmount     { get; set; }
        /** Tax name for the customer country (GST / VAT / Sales Tax - Quote_Tax_Setting__mdt). */
        @AuraEnabled public String taxName       { get; set; }
        /** Import tariff line: shown only when a tariff applies. */
        @AuraEnabled public Boolean hasTariff    { get; set; }
        @AuraEnabled public String tariffLabel   { get; set; }
        @AuraEnabled public String tariffAmount  { get; set; }
        @AuraEnabled public String grandTotal    { get; set; }
        @AuraEnabled public String totalWords    { get; set; }
        /** Pallet charges (Account method = Separate): shown apart, NOT in the grand total until PGP confirms (29-Oct-2026). */
        @AuraEnabled public Boolean hasPalletCharge   { get; set; }
        @AuraEnabled public String palletChargeTotal  { get; set; }
        /** [USA] Region (US/Canada) selects the US PDF layout; us/usMoq carry its values. */
        @AuraEnabled public String region            { get; set; }
        @AuraEnabled public Map<String, String> us   { get; set; }
        @AuraEnabled public List<List<String>> usMoq { get; set; }
    }

    /** Per-line working data: the line, its pricing records and calculated values. */
    private class LineCtx {
        SObject qli;
        SObject deco;                         // Is_MOQ__c = false record
        List<SObject> tiers = new List<SObject>(); // Is_MOQ__c = true, by MOQ_Number__c
        SObject selected;                     // selected tier
        Map<String, Object> calc = new Map<String, Object>();
        Decimal per1000 = 0;
        Decimal lineValue = 0;
        Decimal dev = 0;
        Decimal qty = 0;
        Decimal rate = 18;
        Decimal tariff = 0;

        /** The pricing record QLP.* paths read: selected tier (MOQ) or decoration record. */
        SObject pricing(Boolean isMoq) {
            return isMoq ? selected : deco;
        }
    }

    // ------------------------------------------------------------------- data

    /**
     * Builds everything the LWC needs to render the quotation. Not cacheable: the
     * action is opened right after Configure Quote saves, so it must read fresh data.
     *
     * @param quoteId the Quote record the action runs on
     * @param gstRate default GST % (App Builder attribute) used when a line has no Tax_Percentage__c
     */
    @AuraEnabled
    public static Quotation getQuotation(Id quoteId, Decimal gstRate) {
        try {
            if (quoteId == null) {
                throw new AuraHandledException('No Quote record was supplied.');
            }
            // tax / tariff defaults for the customer country (Quote_Tax_Setting__mdt, 28-Oct-2026)
            QuoteTaxSettings.Setting taxSetting = QuoteTaxSettings.forQuote(quoteId);
            Decimal defaultRate = taxSetting.taxPercent != null ? taxSetting.taxPercent : ((gstRate == null) ? 18 : gstRate);
            currentTaxName = taxSetting.taxLabel;
            defaultTariff = taxSetting.tariffPercent == null ? 0 : taxSetting.tariffPercent;

            SObject quote = queryQuote(quoteId);
            moneyPrefix = prefixFor((String) quote.get('CurrencyIsoCode'));
            // [USA] the US / Canada price quotation is always shown in USD
            String regionCode = (String) readPath(quote, 'Region__c');
            if (regionCode == 'US' || regionCode == 'Canada') {
                moneyPrefix = '$ ';
            }
            // Currency-symbol flag (Quote_Display_Setting__mdt): hide the Rs. / $ symbol unless turned on
            if (!showCurrencySymbol()) {
                moneyPrefix = '';
            }
            accountPalletMethod = readPath(quote, 'Account.Pallet_Pricing_Method__c');
            List<SObject> items = queryLineItems(quoteId);
            Map<Id, List<SObject>> pricingByLine = queryPricing(quoteId);

            Boolean isMoq = resolveIsMoq(quote, pricingByLine);
            List<LineCtx> contexts = new List<LineCtx>();
            for (SObject li : items) {
                contexts.add(buildLineContext(li, pricingByLine.get((Id) li.get('Id')), isMoq, defaultRate));
            }

            Quotation q = new Quotation();
            q.isMoq         = isMoq;
            q.pricingMethod = isMoq ? METHOD_MOQ : METHOD_PRODUCT;
            q.customerName  = resolve(quote, null, null, fd('Customer', 'Account.Name', ''));
            q.headerRows    = buildHeaderRows(quote, contexts, isMoq);
            q.subtitle      = subtitle(quote, contexts.size(), isMoq);
            q.footerText    = 'Price Quotation ' + resolve(quote, null, null, fd('', 'QuoteNumber', '-')) +
                              ' · ' + resolve(quote, null, null, fd('', 'Name', '-')) +
                              (String.isBlank(q.customerName) ? '' : ' · ' + q.customerName);
            q.lines         = new List<LineBlock>();
            q.logoUrl       = logoUrl();

            Decimal goods = 0;
            Decimal tooling = 0;
            Decimal qty = 0;
            Decimal gst = 0;
            Decimal tariffAmt = 0;
            Decimal palletTotal = 0;
            Set<Decimal> tariffRates = new Set<Decimal>();
            Set<Decimal> rates = new Set<Decimal>();
            for (LineCtx ctx : contexts) {
                q.lines.add(isMoq ? buildMoqBlock(ctx) : buildProductBlock(ctx));
                goods   += ctx.lineValue;
                tooling += ctx.dev;
                qty     += ctx.qty;
                gst     += (ctx.lineValue + ctx.dev) * ctx.rate / 100;
                tariffAmt += (ctx.lineValue + ctx.dev) * ctx.tariff / 100;
                if (ctx.tariff != 0) {
                    tariffRates.add(ctx.tariff);
                }
                rates.add(ctx.rate);
                palletTotal += toDecimal(ctx.calc.get('palletCharge'));
            }
            if (rates.isEmpty()) {
                rates.add(defaultRate);
            }
            gst = gst.setScale(2, System.RoundingMode.HALF_UP);
            Decimal net = goods + tooling;

            q.totalQuantity = formatNumber(qty);
            q.goodsValue    = money(goods);
            q.toolingTotal  = money(tooling);
            q.hasTooling    = tooling != 0;
            q.netBeforeTax  = money(net);
            q.gstLabel      = rates.size() == 1
                ? stripTrailingZeros(new List<Decimal>(rates)[0]) + '%'
                : 'line rates';
            q.gstAmount     = money(gst);
            q.taxName       = taxSetting.taxLabel;
            tariffAmt       = tariffAmt.setScale(2, System.RoundingMode.HALF_UP);
            q.hasTariff     = tariffAmt != 0;
            q.tariffLabel   = taxSetting.tariffLabel + ' at ' + (tariffRates.size() == 1 ? stripTrailingZeros(new List<Decimal>(tariffRates)[0]) + '%' : 'line rates');
            q.tariffAmount  = money(tariffAmt);
            q.grandTotal    = money(net + gst + tariffAmt);
            q.totalWords    = amountInWords(net + gst + tariffAmt);
            q.hasPalletCharge   = palletTotal != 0;
            q.palletChargeTotal = money(palletTotal);
            q.region = (String) readPath(quote, 'Region__c');
            if (q.region == 'US' || q.region == 'Canada') {
                // US PDF values are best-effort: never let them break the quotation
                try {
                    buildUs(q, quote, contexts);
                } catch (Exception be) {
                    /* ignore - usBody falls back to placeholders */
                }
            }
            return q;
        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw new AuraHandledException('Unable to load the quotation: ' + e.getMessage());
        }
    }

    // ----------------------------------------------------------- [USA] US PDF

    /** [USA] Populates the values the US PDF (PgpQuotationHtml.usBody) prints, blocks A-F. */
    private static void buildUs(Quotation q, SObject quote, List<LineCtx> contexts) {
        SObject li = contexts.isEmpty() ? null : contexts[0].qli;
        Map<String, String> m = new Map<String, String>();
        // A - header grid
        // UFRS-27: SAP sold-to number when it exists, else the prospect's account number
        m.put('customerNo',    usFirst(readPath(quote, 'Sold_to__c'), readPath(quote, 'Account.AccountNumber')));
        m.put('customerName',  q.customerName);
        m.put('quotationDate', usDate(readPath(quote, 'CreatedDate')));
        m.put('quotationNo',   us(readPath(quote, 'QuoteNumber')));
        m.put('contact',       us(readPath(quote, 'Contact.Name')));
        m.put('partDesc',      li == null ? '' : us(readPath(li, 'Customer_Part_Description__c')));
        m.put('plant',         li == null ? '' : us(readPath(li, 'Plant__c')));
        m.put('projectNo',     us(readPath(quote, 'Opportunity.Name')));
        m.put('matNo',         li == null ? '' : usFirst(readPath(li, 'Product2.ProductCode'), readPath(li, 'Product2.Drawing_No__c')));
        m.put('glassType',     li == null ? '' : us(readPath(li, 'Product2.Glass_Type_2__c')));
        m.put('marketSegment', us(readPath(quote, 'LoB__c')));
        m.put('salesRep',      us(readPath(quote, 'Owner.Name')));
        Decimal g = li == null ? 0 : toDecimal(readPath(li, 'Product2.Weight__c'));
        m.put('wtGrams',       g == 0 ? '' : stripTrailingZeros(g));
        m.put('wtOz',          g == 0 ? '' : stripTrailingZeros((g / 28.3495).setScale(2, System.RoundingMode.HALF_UP)));
        m.put('sort',          li == null ? '' : us(readPath(li, 'Sort__c')));
        m.put('glassColor',    li == null ? '' : us(readPath(li, 'Product2.Glass_Colour__c')));
        m.put('priorQuote',    us(readPath(quote, 'Previous_Quote__c')));
        m.put('csr',           usFirst(readPath(quote, 'CSR__c'), readPath(quote, 'Account.CSR__c')));
        m.put('pds',           li == null ? '' : usYn(readPath(li, 'Product2.PDI__c')));
        m.put('firePolish',    li == null ? '' : usYn(readPath(li, 'Product2.Fire_Polish__c')));
        m.put('neckFinish',    li == null ? '' : us(readPath(li, 'Product2.Neck_Finish__c')));
        // B - quantities & prices
        m.put('annualQty',     us(readPath(quote, 'Opportunity.Estimated_Annual_Volume__c')));
        m.put('packaging',     us(readPath(quote, 'Packaging__c')));
        m.put('palletPrice',   li == null ? '' : money(toDecimal(readPath(li, 'Pallet_Charge__c'))));
        // UFRS-25/33/48: pallet qty, pallets per 40' FCL and qty per 40' FCL (from the line's Unit of Measure)
        Decimal usPerPallet  = li == null ? 0 : toDecimal(readPath(li, 'Qty_Per_Pallet__c'));
        Decimal usPalletsFcl = li == null ? 0 : toDecimal(readPath(li, 'Pallets_Per_Container__c'));
        m.put('qtyPerPallet',  usPerPallet == 0 ? '' : stripTrailingZeros(usPerPallet));
        m.put('palletsPerFcl', usPalletsFcl == 0 ? '' : stripTrailingZeros(usPalletsFcl));
        m.put('qtyPerFcl',     (usPerPallet > 0 && usPalletsFcl > 0) ? stripTrailingZeros(usPerPallet * usPalletsFcl) : '');
        // C - mold participation
        m.put('tooling',       contexts.isEmpty() ? '' : money(contexts[0].dev));
        // D - make & ship / remarks / terms
        m.put('incoTerm',      us(readPath(quote, 'Inco_Term__c')));
        m.put('incoLocation',  us(readPath(quote, 'Inco_Location__c')));
        m.put('incoLocationId', us(readPath(quote, 'Inco_Terms_Location_ID__c')));
        m.put('sapRfq',        us(readPath(quote, 'Opportunity.SAP_RFQ_Number__c')));
        // UFRS-22: tariff line (printed only when Tariff recovery = Yes) - show the % and the $ value
        m.put('tariffRecovery', li == null ? '' : us(readPath(li, 'Tariff_Recovery__c')));
        Decimal tPct = li == null ? 0 : toDecimal(readPath(li, 'Tariff_Percentage__c'));
        m.put('tariffPct',     tPct == 0 ? '' : stripTrailingZeros(tPct) + '%');
        m.put('tariffAmount',  q.hasTariff ? q.tariffAmount : '');
        m.put('specialConditions', usStripTags(us(readPath(quote, 'Special_Conditions__c'))));
        m.put('shippingFrom',  us(readPath(quote, 'Shipping_From__c')));
        m.put('shipTo',        usStripTags(us(readPath(quote, 'Account_Ship_to_Address__c'))));
        m.put('aql',           us(readPath(quote, 'AQL__c')));
        m.put('tcTemplate',    q.region == 'Canada' ? 'Canada terms' : 'US standard terms');
        m.put('paymentTerms',  us(readPath(quote, 'Payment_Terms__c')));
        m.put('validUntil',    usDate(readPath(quote, 'ExpirationDate')));
        m.put('moneyPrefix',   moneyPrefix);
        // UFRS-35: per-region template text (entity, address, T&C, signatory, payment & tax wording).
        // Structure is wired now; Finance loads the actual text into the US / Canada records later.
        Quote_Region_Template__mdt tpl = Quote_Region_Template__mdt.getInstance(q.region == 'Canada' ? 'Canada' : 'US');
        if (tpl != null) {
            m.put('entityName',    us(tplText(tpl.Entity_Name__c)));
            m.put('entityAddress', us(tplText(tpl.Entity_Address__c)));
            m.put('signatory',     us(tplText(tpl.Signatory__c)));
            m.put('tcText',        us(tplText(tpl.Terms_And_Conditions__c)));
            m.put('paymentNote',   us(tplText(tpl.Payment_Terms_Text__c)));
            m.put('taxNote',       us(tplText(tpl.Tax_Currency_Note__c)));
            m.put('logoUrl',       us(tpl.Logo_URL__c));
            if (String.isNotBlank(tpl.TC_Template_Label__c)) {
                m.put('tcTemplate', tpl.TC_Template_Label__c);
            }
        }
        // UFRS-22: tariff entry mode ($ or %) and the $ value per 1,000, for the screen round-trip
        m.put('tariffMode',  li == null ? '' : us(readPath(li, 'Tariff_Entry_Mode__c')));
        m.put('tariffValue', li == null ? '' : (toDecimal(readPath(li, 'Tariff_Value_Per_M__c')) == 0 ? '' : money(toDecimal(readPath(li, 'Tariff_Value_Per_M__c')))));
        q.us = m;
        // MOQ block: {tier, release qty per M, glass price /M, glass price incl. tariff /M}
        // UFRS-22: the glass price including tariff is printed beside the glass price per tier.
        q.usMoq = new List<List<String>>();
        if (!contexts.isEmpty()) {
            for (SObject t : contexts[0].tiers) {
                Decimal mq = toDecimal(readPath(t, 'MOQ_Quantity__c'));
                Decimal pr = toDecimal(readPath(t, 'Total_Price__c'));
                String incl = (pr != 0 && tPct != 0) ? money(pr * (1 + tPct / 100)) : '';
                q.usMoq.add(new List<String>{ 'T' + (q.usMoq.size() + 1), mq == 0 ? '' : stripTrailingZeros(mq / 1000), pr == 0 ? '' : money(pr), incl });
            }
        }
    }

    private static String us(Object raw) {
        return raw == null ? '' : String.valueOf(raw);
    }
    // UFRS-35: drop unfilled Finance placeholders (e.g. "[US entity address - pending Finance]")
    // so they never print; the US renderer then applies its own defaults / suppresses the row.
    // When Finance loads real text into the region record it prints normally.
    private static String tplText(String v) {
        if (String.isBlank(v)) { return ''; }
        String t = v.trim();
        if (t.startsWith('[') || t.containsIgnoreCase('pending Finance')) { return ''; }
        return v;
    }
    private static String usFirst(Object a, Object b) {
        String sa = us(a);
        return String.isNotBlank(sa) ? sa : us(b);
    }
    private static String usYn(Object raw) {
        if (raw == null) { return ''; }
        if (raw instanceof Boolean) { return ((Boolean) raw) ? 'Yes' : 'No'; }
        return String.valueOf(raw);
    }
    private static String usDate(Object raw) {
        if (raw instanceof Datetime) { return ((Datetime) raw).format('MM/dd/yyyy'); }
        if (raw instanceof Date) { Date d = (Date) raw; return Datetime.newInstance(d.year(), d.month(), d.day()).format('MM/dd/yyyy'); }
        return us(raw);
    }
    private static String usStripTags(String s) {
        return s == null ? '' : s.replaceAll('<br\\s*/?>', ', ').replaceAll('<[^>]+>', '').replaceAll('(,\\s*)+', ', ').trim();
    }

    /** Pricing_Method__c decides; when blank, MOQ records on the quote mean MOQ-Based. */
    private static Boolean resolveIsMoq(SObject quote, Map<Id, List<SObject>> pricingByLine) {
        String method = String.valueOf(readPath(quote, METHOD_FIELD));
        if (method == METHOD_MOQ) {
            return true;
        }
        if (method == METHOD_PRODUCT) {
            return false;
        }
        for (List<SObject> recs : pricingByLine.values()) {
            for (SObject r : recs) {
                if (r.get('Is_MOQ__c') == true) {
                    return true;
                }
            }
        }
        return false;
    }

    private static String subtitle(SObject quote, Integer count, Boolean isMoq) {
        String cur = String.valueOf(readPath(quote, 'CurrencyIsoCode'));
        String money = (String.isBlank(cur) || cur == 'INR') ? 'INR (Rs.)' : cur;
        String what = isMoq
            ? count + (count == 1 ? ' product' : ' products')
            : count + (count == 1 ? ' line item' : ' line items');
        Object rev = readPath(quote, 'Revision_Number__c');
        String revText = (rev instanceof Decimal && (Decimal) rev > 1) ? 'Revision ' + ((Decimal) rev).intValue() + ' · ' : '';
        return revText + (isMoq ? 'MOQ-based pricing' : 'Product-based pricing') + ' · ' + what +
               ' · All prices in ' + money + ' per 1,000 pieces';
    }

    /** Static resource holding the letterhead logo. */
    private static final String LOGO_RESOURCE = 'PGP_logo';

    /**
     * Absolute URL to the PGP_logo static resource. Blob.toPdf() silently drops
     * `data:` URIs but does fetch an absolute `https://<org>/resource/<name>`
     * URL, and the same URL renders on the LWC sheet. Returns null when the
     * resource is missing, so the LWC falls back to the text logo mark.
     */
    private static String logoUrl() {
        try {
            List<StaticResource> res = [
                SELECT Id FROM StaticResource WHERE Name = :LOGO_RESOURCE LIMIT 1
            ];
            if (res.isEmpty()) {
                return null;
            }
            return URL.getOrgDomainUrl().toExternalForm() + '/resource/' + LOGO_RESOURCE;
        } catch (Exception e) {
            return null;
        }
    }

    // ---------------------------------------------------------------- queries

    private static SObject queryQuote(Id quoteId) {
        Set<String> fields = new Set<String>{ 'Id', 'Name', 'QuoteNumber', 'CurrencyIsoCode', 'Owner.Name', 'Account.CSR__c', 'Revision_Number__c', METHOD_FIELD,
            'Account.Pallet_Pricing_Method__c',
            // [USA] fields the US PDF (usBody) reads; keepExisting drops any not yet created
            'Region__c', 'Opportunity.Name', 'Sold_to__c', 'LoB__c', 'Packaging__c', 'Payment_Terms__c',
            'ExpirationDate', 'CreatedDate', 'Inco_Term__c', 'Inco_Location__c', 'Shipping_From__c', 'Account_Ship_to_Address__c',
            'AQL__c', 'Date_Desired__c', 'Previous_Quote__c', 'Contact.Name', 'CSR__c',
            'Target_Price__c', 'Opportunity.Estimated_Annual_Volume__c', 'Opportunity.SAP_RFQ_Number__c',
            'Account.AccountNumber', 'Inco_Terms_Location_ID__c', 'Special_Conditions__c' };
        for (List<FieldDef> row : HEADER_ROWS) {
            addPaths(fields, row, false);
        }
        String soql = 'SELECT ' + String.join(keepExisting('Quote', fields), ',') +
                      ' FROM Quote WHERE Id = :quoteId LIMIT 1';
        List<SObject> rows = Database.query(soql);
        if (rows.isEmpty()) {
            throw new AuraHandledException('Quote not found.');
        }
        return Security.stripInaccessible(AccessType.READABLE, rows).getRecords()[0];
    }

    private static List<SObject> queryLineItems(Id quoteId) {
        Set<String> fields = new Set<String>(LINE_BASE_FIELDS);
        addPaths(fields, SPEC_FIELDS, false);
        addPaths(fields, PRODUCT_TERMS, false);
        addPaths(fields, MOQ_COMMERCIAL, false);
        addPaths(fields, MOQ_LOGISTICS, false);
        addPaths(fields, new List<FieldDef>{ SPEC_LAST_PRODUCT }, false);
        String soql = 'SELECT ' + String.join(keepExisting('QuoteLineItem', fields), ',') +
                      ' FROM QuoteLineItem WHERE QuoteId = :quoteId ORDER BY LineNumber';
        return Security.stripInaccessible(AccessType.READABLE, Database.query(soql)).getRecords();
    }

    /**
     * Quote_Line_Pricing__c records of the quote, grouped by quote line, MOQ tiers in
     * MOQ_Number__c order. Returns an empty map when the object is not available to the user.
     */
    private static Map<Id, List<SObject>> queryPricing(Id quoteId) {
        Map<Id, List<SObject>> out = new Map<Id, List<SObject>>();
        if (Schema.getGlobalDescribe().get(PRICING_OBJECT) == null ||
            !Schema.getGlobalDescribe().get(PRICING_OBJECT).getDescribe().isAccessible()) {
            return out;
        }
        Set<String> fields = new Set<String>(PRICING_BASE_FIELDS);
        for (List<String> c : DECO_COMPONENTS) {
            fields.add(c[1]);
            if (c[2] != null) {
                fields.add(c[2]);
            }
        }
        addPaths(fields, MOQ_COMMERCIAL, true);
        addPaths(fields, MOQ_LOGISTICS, true);
        addPaths(fields, PRODUCT_TERMS, true);
        try {
            String soql = 'SELECT ' + String.join(keepExisting(PRICING_OBJECT, fields), ',') +
                          ' FROM ' + PRICING_OBJECT + ' WHERE Quote__c = :quoteId' +
                          ' ORDER BY Quote_Line_Item__c, MOQ_Number__c NULLS LAST, CreatedDate';
            for (SObject r : Security.stripInaccessible(AccessType.READABLE, Database.query(soql)).getRecords()) {
                Id lineId = (Id) readPath(r, 'Quote_Line_Item__c');
                if (lineId == null) {
                    continue;
                }
                if (!out.containsKey(lineId)) {
                    out.put(lineId, new List<SObject>());
                }
                out.get(lineId).add(r);
            }
        } catch (Exception e) {
            return new Map<Id, List<SObject>>();
        }
        return out;
    }

    /** Adds the field paths of a config list: QLI / Quote paths, or (pricing=true) the QLP.* ones. */
    private static void addPaths(Set<String> fields, List<FieldDef> defs, Boolean pricing) {
        for (FieldDef f : defs) {
            if (String.isBlank(f.api)) {
                continue;
            }
            for (String p : f.api.split('\\|')) {
                if (p.startsWith(PREFIX_CALC)) {
                    continue;
                }
                if (pricing && p.startsWith(PREFIX_QLP)) {
                    fields.add(p.removeStart(PREFIX_QLP));
                } else if (!pricing && !p.startsWith(PREFIX_QLP)) {
                    fields.add(p);
                }
            }
        }
    }

    private static Map<String, Map<String, Schema.SObjectField>> describeCache =
        new Map<String, Map<String, Schema.SObjectField>>();

    private static Map<String, Schema.SObjectField> fieldMap(Schema.SObjectType t) {
        String key = String.valueOf(t);
        if (!describeCache.containsKey(key)) {
            describeCache.put(key, t.getDescribe().fields.getMap());
        }
        return describeCache.get(key);
    }

    /**
     * Drops any configured path that does not exist, so a missing field degrades to the
     * fallback instead of breaking the query. Relationship paths (Product2.Weight__c) are
     * checked on both the lookup and the field on the related object.
     */
    private static List<String> keepExisting(String objectApiName, Set<String> fields) {
        Map<String, Schema.SObjectField> describe = fieldMap(Schema.getGlobalDescribe().get(objectApiName));
        List<String> kept = new List<String>();
        for (String f : fields) {
            if (!f.contains('.')) {
                if (describe.containsKey(f.toLowerCase())) {
                    kept.add(f);
                }
                continue;
            }
            String rel  = f.substringBefore('.');
            String tail = f.substringAfter('.');
            String lookupKey = rel.endsWith('__r') ? rel.removeEnd('__r') + '__c' : rel + 'Id';
            Schema.SObjectField lookup = describe.get(lookupKey.toLowerCase());
            if (lookup == null || tail.contains('.')) {
                continue;
            }
            for (Schema.SObjectType target : lookup.getDescribe().getReferenceTo()) {
                if (fieldMap(target).containsKey(tail.toLowerCase())) {
                    kept.add(f);
                    break;
                }
            }
        }
        kept.sort();
        return kept;
    }

    // ------------------------------------------------------------ calculation

    private static LineCtx buildLineContext(SObject li, List<SObject> pricing, Boolean isMoq, Decimal defaultRate) {
        LineCtx ctx = new LineCtx();
        ctx.qli = li;
        for (SObject r : (pricing == null ? new List<SObject>() : pricing)) {
            if (r.get('Is_MOQ__c') == true) {
                if (readPath(r, 'MOQ_Quantity__c') != null) { // blank MOQ columns are not quoted
                    ctx.tiers.add(r);
                }
            } else if (ctx.deco == null) {
                ctx.deco = r;
            }
        }
        ctx.qty = toDecimal(readPath(li, 'Quantity'));
        ctx.selected = selectedTier(ctx.tiers, ctx.qty);

        Decimal rate = toDecimalOrNull(readPath(li, 'Tax_Percentage__c'));
        ctx.rate = (rate == null) ? defaultRate : rate;
        Decimal tariffPct = toDecimalOrNull(readPath(li, 'Tariff_Percentage__c'));
        ctx.tariff = (tariffPct == null) ? defaultTariff : tariffPct;

        SObject decoSource = isMoq ? ctx.selected : ctx.deco;
        String decoType = String.valueOf(readPath(decoSource, 'Decoration_Type__c'));
        // Decoration Type is Yes / No (older values: PLAIN / N/A = no decoration, any other process = decorated)
        Boolean decorated = String.isNotBlank(decoType) && !new Set<String>{ 'No', 'N/A', 'PLAIN' }.contains(decoType);
        decoType = decorated ? 'Yes' : NO_DECORATION;

        if (isMoq && ctx.selected != null) {
            ctx.per1000 = tierTotal(ctx.selected);
            if (ctx.qty == 0) {
                ctx.qty = toDecimal(readPath(ctx.selected, 'MOQ_Quantity__c'));
            }
            Decimal moqQty = toDecimalOrNull(readPath(ctx.selected, 'MOQ_Quantity__c'));
            Decimal glassQty = toDecimalOrNull(readPath(ctx.selected, 'MOQ_For_Glass__c'));
            // Decoration MOQ = the MOQ_For_Glass__c value (renamed 14-Oct-2026); only when decorated
            ctx.calc.put('moqGlass', moqQty);
            ctx.calc.put('moqDeco', decorated ? (glassQty != null ? glassQty : moqQty) : null);
        } else {
            ctx.per1000 = plainGlass(li) + (decorated ? decorationSum(ctx.deco) : 0);
        }
        ctx.lineValue = (ctx.per1000 * ctx.qty / 1000).setScale(2, System.RoundingMode.HALF_UP);
        ctx.dev = readPath(li, 'Development_Charges_Config__c') == 'PGP' ? 0
            : toDecimal(readPath(li, 'Deco_Tooling__c')) + toDecimal(readPath(li, 'Glass_Tooling__c'));

        // UFRS-25/33/48: pallet qty & pallets-per-container now live on the line (from Unit of Measure),
        // not the removed Product2.Pieces_Per_Pallet__c / Pallets_Per_Container__c fields.
        Decimal perPallet = toDecimal(readPath(li, 'Qty_Per_Pallet__c'));
        Decimal pallets   = toDecimal(readPath(li, 'Pallets_Per_Container__c'));

        ctx.calc.put('decoType', decoType);
        ctx.calc.put('decoRequired', decorated ? 'Yes' : 'No');
        ctx.calc.put('qtyPerFcl', (perPallet > 0 && pallets > 0) ? perPallet * pallets : null);
        ctx.calc.put('totalDev', ctx.dev);
        ctx.calc.put('lineValue', ctx.lineValue);
        ctx.calc.put('taxLabel', (currentTaxName == null ? '' : currentTaxName + ' ') + stripTrailingZeros(ctx.rate) + '%');
        ctx.calc.put('tariffLabel', ctx.tariff == 0 ? null : stripTrailingZeros(ctx.tariff) + '%');
        // Pallet pricing: method from the customer Account; the line Pallet Charge only when Separate
        Object palletMethod = accountPalletMethod;
        ctx.calc.put('palletMethod', palletMethod == 'Separate' ? 'Charged separately' : (palletMethod == 'Included' ? 'Included in price' : null));
        ctx.calc.put('palletCharge', palletMethod == 'Separate' ? readPath(li, 'Pallet_Charge__c') : null);
        return ctx;
    }

    /** Is_Selected__c tier, else the tier matching the line quantity, else the first. */
    private static SObject selectedTier(List<SObject> tiers, Decimal qty) {
        if (tiers.isEmpty()) {
            return null;
        }
        for (SObject t : tiers) {
            if (t.get('Is_Selected__c') == true) {
                return t;
            }
        }
        for (SObject t : tiers) {
            if (toDecimal(readPath(t, 'MOQ_Quantity__c')) == qty) {
                return t;
            }
        }
        return tiers[0];
    }

    /** Plain glass price per 1,000 on the line (quoted, else the SAP base price). */
    private static Decimal plainGlass(SObject li) {
        Decimal quoted = toDecimalOrNull(readPath(li, 'Base_Price_PGL_Quoted__c'));
        return quoted != null ? quoted : toDecimal(readPath(li, 'Base_Price_PGL__c'));
    }

    private static Decimal decorationSum(SObject rec) {
        Decimal sum = 0;
        for (List<String> c : DECO_COMPONENTS) {
            sum += toDecimal(readPath(rec, c[1]));
        }
        return sum;
    }

    /** Tier total per 1,000 (formula Total_Price__c, or the sum of its components). */
    private static Decimal tierTotal(SObject tier) {
        Decimal formula = toDecimalOrNull(readPath(tier, 'Total_Price__c'));
        if (formula != null) {
            return formula;
        }
        return toDecimal(readPath(tier, 'Plain_Glass_Price__c')) + decorationSum(tier) +
               toDecimal(readPath(tier, 'Packing_Palletisation_Price__c'));
    }

    // ------------------------------------------------------------------ build

    private static List<List<Cell>> buildHeaderRows(SObject quote, List<LineCtx> lines, Boolean isMoq) {
        List<List<Cell>> out = new List<List<Cell>>();
        for (List<FieldDef> row : HEADER_ROWS) {
            List<Cell> cells = new List<Cell>();
            for (FieldDef f : row) {
                cells.add(new Cell(f.label, resolve(quote, null, null, f)));
            }
            out.add(cells);
        }
        Datetime lastSync;
        for (LineCtx ctx : lines) {
            Object v = readPath(ctx.qli, 'Last_SAP_Sync__c');
            if (v instanceof Datetime && (lastSync == null || (Datetime) v > lastSync)) {
                lastSync = (Datetime) v;
            }
        }
        // pricing basis and line count are in the subtitle, so this row carries the people + sync time
        out.add(new List<Cell>{
            new Cell('Sales Representative', resolve(quote, null, null, fd('', 'Owner.Name', '-'))),
            new Cell('CSR', resolve(quote, null, null, fd('', 'Account.CSR__c', '-'))),
            new Cell('SAP Price Last Synced', lastSync == null ? 'Not synced' : formatValue(lastSync, FMT_DATETIME))
        });
        return out;
    }

    private static LineBlock baseBlock(LineCtx ctx, FieldDef lastSpec, Boolean isMoq) {
        LineBlock b = new LineBlock();
        b.title      = lineTitle(ctx.qli);
        List<FieldDef> spec = new List<FieldDef>(SPEC_FIELDS);
        spec.add(lastSpec);
        b.specRows   = pairRows(ctx, spec, isMoq);
        b.totalPrice = money(ctx.per1000);
        b.quantity   = formatNumber(ctx.qty);
        b.tooling    = money(ctx.dev);
        b.lineValue  = money(ctx.lineValue);
        b.hasTiers   = false;
        b.selectedIndex = -1;
        return b;
    }

    /** Product-Based block: spec, price build-up, total, terms. */
    private static LineBlock buildProductBlock(LineCtx ctx) {
        LineBlock b = baseBlock(ctx, SPEC_LAST_PRODUCT, false);
        List<Cell> price = new List<Cell>{
            new Cell('SAP Reference Price (Std)', money(toDecimal(readPath(ctx.qli, 'Standard_Price_1000_Pcs__c')))),
            new Cell('Plain Glass Price', money(plainGlass(ctx.qli)))
        };
        if ('Yes'.equals(ctx.calc.get('decoRequired'))) {
            for (List<String> c : DECO_COMPONENTS) {
                Decimal v = toDecimal(readPath(ctx.deco, c[1]));
                if (v != 0) {
                    price.add(new Cell(componentLabel(c, ctx.deco), money(v)));
                }
            }
        }
        b.priceRows = chunk(price);
        b.termRows  = pairRows(ctx, PRODUCT_TERMS, false);
        return b;
    }

    /** MOQ-Based block: spec, tier table, selected tier + commercial terms, logistics. */
    private static LineBlock buildMoqBlock(LineCtx ctx) {
        LineBlock b = baseBlock(ctx, SPEC_LAST_MOQ, true);
        b.hasTiers       = !ctx.tiers.isEmpty();
        b.commercialRows = pairRows(ctx, MOQ_COMMERCIAL, true);
        b.logisticsRows  = pairRows(ctx, MOQ_LOGISTICS, true);
        b.tierHeaders    = new List<String>();
        b.tierRows       = new List<TierRow>();
        if (!b.hasTiers) {
            return b;
        }
        for (Integer i = 0; i < ctx.tiers.size(); i++) {
            SObject t = ctx.tiers[i];
            if (t === ctx.selected) {
                b.selectedIndex = i;
            }
            b.tierHeaders.add('MOQ ' + formatNumber(toDecimal(readPath(t, 'MOQ_Quantity__c'))));
        }
        String std = money(toDecimal(readPath(ctx.qli, 'Standard_Price_1000_Pcs__c')));
        List<String> stdRow = new List<String>();
        for (SObject t : ctx.tiers) {
            stdRow.add(std);
        }
        b.tierRows.add(new TierRow('SAP Reference Price (Std)', stdRow, false));
        b.tierRows.add(tierRow(ctx.tiers, 'Plain Glass Price', 'Plain_Glass_Price__c', true));
        if ('Yes'.equals(ctx.calc.get('decoRequired'))) {
            for (List<String> c : DECO_COMPONENTS) {
                TierRow r = tierRow(ctx.tiers, componentLabel(c, ctx.selected), c[1], false);
                if (r != null) {
                    b.tierRows.add(r);
                }
            }
        }
        b.tierRows.add(tierRow(ctx.tiers, 'Packing / Palletisation', 'Packing_Palletisation_Price__c', true));
        List<String> totals = new List<String>();
        for (SObject t : ctx.tiers) {
            totals.add(money(tierTotal(t)));
        }
        b.tierRows.add(new TierRow('Total Price per 1,000 pcs (before tax)', totals, true));

        Integer moqNo = toDecimal(readPath(ctx.selected, 'MOQ_Number__c')).intValue();
        b.selectedTierLabel = 'MOQ ' + (moqNo > 0 ? String.valueOf(moqNo) : String.valueOf(b.selectedIndex + 1)) +
            ' - ' + formatNumber(toDecimal(readPath(ctx.selected, 'MOQ_Quantity__c'))) + ' pcs';
        return b;
    }

    /** One component across the tiers; null when every tier is zero and `always` is false. */
    private static TierRow tierRow(List<SObject> tiers, String label, String field, Boolean always) {
        List<String> values = new List<String>();
        Boolean nonZero = false;
        for (SObject t : tiers) {
            Decimal v = toDecimal(readPath(t, field));
            nonZero = nonZero || v != 0;
            values.add(money(v));
        }
        return (nonZero || always) ? new TierRow(label, values, false) : null;
    }

    /** "Other Decoration 1 Price" becomes "<chosen process> Price" when a process is picked. */
    private static String componentLabel(List<String> component, SObject rec) {
        if (component[2] == null) {
            return component[0];
        }
        Object name = readPath(rec, component[2]);
        return (name == null || String.isBlank(String.valueOf(name)))
            ? component[0]
            : String.valueOf(name) + ' Price';
    }

    private static List<List<Cell>> pairRows(LineCtx ctx, List<FieldDef> defs, Boolean isMoq) {
        List<Cell> cells = new List<Cell>();
        for (FieldDef f : defs) {
            if (f.onlyWithTooling && ctx.dev == 0) {
                continue;
            }
            String value = resolve(ctx.qli, ctx.pricing(isMoq), ctx.calc, f);
            if (f.skipIfBlank && isBlankValue(value, f)) {
                continue;
            }
            cells.add(new Cell(f.label, value));
        }
        return chunk(cells);
    }

    /** True when a resolved value means 'nothing entered': blank, the fallback, '-' or zero. */
    @TestVisible
    private static Boolean isBlankValue(String value, FieldDef f) {
        if (String.isBlank(value) || value == f.fallback || value == '-') {
            return true;
        }
        return value.replaceAll('Rs\\.?|[A-Z]{3}|[0.,\\s]', '').length() == 0;
    }

    /** Two label/value pairs per row (four table columns). */
    private static List<List<Cell>> chunk(List<Cell> cells) {
        List<List<Cell>> out = new List<List<Cell>>();
        for (Integer i = 0; i < cells.size(); i += 2) {
            List<Cell> row = new List<Cell>{ cells[i] };
            if (i + 1 < cells.size()) {
                row.add(cells[i + 1]);
            }
            out.add(row);
        }
        return out;
    }

    private static String lineTitle(SObject li) {
        Object product = readPath(li, 'Product2.Name');
        String name = (product == null) ? '' : clean(String.valueOf(product));
        return String.isBlank(name) ? LI_NAME_FALLBACK : name;
    }

    /** Reads a mapped value (first non-blank of 'A|B'), falling back to the static value. */
    private static String resolve(SObject record, SObject pricing, Map<String, Object> calc, FieldDef f) {
        if (String.isBlank(f.api)) {
            return f.fallback;
        }
        for (String path : f.api.split('\\|')) {
            Object raw;
            if (path.startsWith(PREFIX_CALC)) {
                raw = (calc == null) ? null : calc.get(path.removeStart(PREFIX_CALC));
            } else if (path.startsWith(PREFIX_QLP)) {
                raw = readPath(pricing, path.removeStart(PREFIX_QLP));
            } else {
                raw = readPath(record, path);
            }
            if (raw == null) {
                continue;
            }
            String text = clean(formatValue(raw, f.fmt));
            if (String.isNotBlank(text)) {
                return text;
            }
        }
        return (f.fmt == FMT_CURRENCY && f.fallback == '0.00') ? moneyPrefix + f.fallback : f.fallback;
    }

    /** Field or one-level relationship value; null when missing, unqueried or inaccessible. */
    private static Object readPath(SObject record, String path) {
        if (record == null || String.isBlank(path)) {
            return null;
        }
        try {
            if (!path.contains('.')) {
                return record.get(path);
            }
            SObject parent = record.getSObject(path.substringBefore('.'));
            return parent == null ? null : parent.get(path.substringAfter('.'));
        } catch (Exception e) {
            return null;
        }
    }

    /**
     * Flattens the HTML that formula / rich-text address fields carry (e.g.
     * "Street<br>City, State<br>Country") into a single readable line, and
     * reduces a value that is only punctuation left over from an empty formula
     * to blank so the caller uses the static fallback instead.
     */
    private static String clean(String s) {
        if (String.isBlank(s)) {
            return '';
        }
        String out = s.replaceAll('(?i)<\\s*br\\s*/?\\s*>', ', ');
        out = out.stripHtmlTags();
        out = out.replaceAll('[ \\t]*\\n[ \\t]*', ', ');
        out = out.replaceAll('(,\\s*){2,}', ', ');
        out = out.replaceAll('\\s{2,}', ' ');
        out = out.replaceAll('^[^A-Za-z0-9]+', '').replaceAll('[,;\\s\\-]+$', '');
        return out.trim();
    }

    // -------------------------------------------------------------- formatting

    private static String formatValue(Object raw, String fmt) {
        if (raw instanceof Boolean) {
            return ((Boolean) raw) ? 'Yes' : 'No';
        }
        if (fmt == FMT_CURRENCY) {
            return money(toDecimal(raw));
        }
        if (fmt == FMT_NUMBER) {
            return formatNumber(toDecimal(raw));
        }
        if (fmt == FMT_DATE || fmt == FMT_DATETIME) {
            String pattern = (fmt == FMT_DATE) ? 'dd-MMM-yyyy' : 'dd-MMM-yyyy, hh:mm a';
            if (raw instanceof Date) {
                Date d = (Date) raw;
                return Datetime.newInstance(d.year(), d.month(), d.day()).format('dd-MMM-yyyy');
            }
            if (raw instanceof Datetime) { return ((Datetime) raw).format(pattern); }
        }
        if (raw instanceof Decimal) {
            return ((Decimal) raw).stripTrailingZeros().toPlainString();
        }
        return String.valueOf(raw);
    }

    private static Decimal toDecimal(Object raw) {
        Decimal d = toDecimalOrNull(raw);
        return d == null ? 0 : d;
    }

    private static Decimal toDecimalOrNull(Object raw) {
        if (raw == null) {
            return null;
        }
        try {
            return Decimal.valueOf(String.valueOf(raw));
        } catch (Exception e) {
            return null;
        }
    }

    /** Indian grouping with two decimals: 1575000 -> 15,75,000.00 */
    /** Currency in front of every amount (21-Oct-2026): 'Rs. ' for INR, else the ISO code. Set per quotation. */
    private static String moneyPrefix = 'Rs. ';

    /** Org-wide flag (Quote_Display_Setting__mdt.Default): show the currency symbol beside money values. */
    @AuraEnabled(cacheable=true)
    public static Boolean getShowCurrencySymbol() {
        return showCurrencySymbol();
    }
    private static Boolean showSymbolCache;
    private static Boolean showCurrencySymbol() {
        if (showSymbolCache == null) {
            showSymbolCache = false;
            Quote_Display_Setting__mdt s = Quote_Display_Setting__mdt.getInstance('Default');
            if (s != null && s.Show_Currency_Symbol__c == true) {
                showSymbolCache = true;
            }
        }
        return showSymbolCache;
    }
    /** Customer-country tax name and default tariff for the quotation being built (28-Oct-2026). */
    private static String currentTaxName = 'GST';
    /** Customer Account pallet pricing method (29-Oct-2026). */
    private static Object accountPalletMethod;
    private static Decimal defaultTariff = 0;

    @TestVisible
    private static String prefixFor(String isoCode) {
        return (String.isBlank(isoCode) || isoCode == 'INR') ? 'Rs. ' : isoCode + ' ';
    }

    /** Formatted amount with the quote currency, e.g. 'Rs. 1,940.00'. */
    public static String money(Decimal value) {
        return moneyPrefix + formatCurrency(value);
    }

    public static String formatCurrency(Decimal value) {
        Decimal v = (value == null) ? 0 : value.setScale(2, System.RoundingMode.HALF_UP);
        Boolean negative = v < 0;
        String plain = v.abs().toPlainString();
        String whole = plain.substringBefore('.');
        String frac  = plain.contains('.') ? plain.substringAfter('.') : '00';
        while (frac.length() < 2) {
            frac += '0';
        }
        return (negative ? '-' : '') + groupIndian(whole) + '.' + frac;
    }

    /** Indian grouping, no decimals: 300000 -> 3,00,000 */
    public static String formatNumber(Decimal value) {
        Decimal v = (value == null) ? 0 : value.setScale(0, System.RoundingMode.HALF_UP);
        return (v < 0 ? '-' : '') + groupIndian(v.abs().toPlainString());
    }

    /**
     * Last three digits, then pairs: 12345678 -> 1,23,45,678.
     * Mirrors the design's \B(?=(\d{2})+(?!\d)) regex without leaning on lookahead.
     */
    private static String groupIndian(String digits) {
        if (digits.length() <= 3) {
            return digits;
        }
        String last3 = digits.substring(digits.length() - 3);
        String rest  = digits.substring(0, digits.length() - 3);
        // Build by prepending. List.add(0, x) would throw on an empty list in Apex.
        String head = '';
        while (rest.length() > 2) {
            head = ',' + rest.substring(rest.length() - 2) + head;
            rest = rest.substring(0, rest.length() - 2);
        }
        return rest + head + ',' + last3;
    }

    private static String stripTrailingZeros(Decimal value) {
        Decimal v = value.setScale(2, System.RoundingMode.HALF_UP);
        return (v == v.round()) ? String.valueOf(v.longValue()) : String.valueOf(v).removeEnd('0');
    }

    private static final List<String> ONES = new List<String>{
        '', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine', 'Ten',
        'Eleven', 'Twelve', 'Thirteen', 'Fourteen', 'Fifteen', 'Sixteen', 'Seventeen',
        'Eighteen', 'Nineteen'
    };
    private static final List<String> TENS = new List<String>{
        '', '', 'Twenty', 'Thirty', 'Forty', 'Fifty', 'Sixty', 'Seventy', 'Eighty', 'Ninety'
    };

    /** Crore/lakh amount in words, matching the design's helper. */
    public static String amountInWords(Decimal value) {
        Long amount = (value == null) ? 0 : value.setScale(0, System.RoundingMode.HALF_UP).longValue();
        if (amount == 0) {
            return 'Rupees Zero only';
        }
        List<String> parts = new List<String>();
        Long crore = amount / 10000000; amount = Math.mod(amount, 10000000);
        Long lakh  = amount / 100000;   amount = Math.mod(amount, 100000);
        Long thou  = amount / 1000;     amount = Math.mod(amount, 1000);
        if (crore > 0) { parts.add(threeDigits(crore.intValue()) + ' Crore'); }
        if (lakh  > 0) { parts.add(threeDigits(lakh.intValue())  + ' Lakh'); }
        if (thou  > 0) { parts.add(threeDigits(thou.intValue())  + ' Thousand'); }
        if (amount > 0) { parts.add(threeDigits(amount.intValue())); }
        return 'Rupees ' + String.join(parts, ' ') + ' only';
    }

    private static String threeDigits(Integer v) {
        if (v >= 100) {
            String out = ONES[v / 100] + ' Hundred';
            Integer rest = Math.mod(v, 100);
            return (rest == 0) ? out : out + ' ' + twoDigits(rest);
        }
        return twoDigits(v);
    }

    private static String twoDigits(Integer v) {
        if (v < 20) {
            return ONES[v];
        }
        Integer unit = Math.mod(v, 10);
        return TENS[v / 10] + (unit == 0 ? '' : ' ' + ONES[unit]);
    }

    // --------------------------------------------------------------------- pdf

    /**
     * Quotation body HTML built in Apex (PgpQuotationHtml, 19-Oct-2026) - the single source
     * for the Create Price Quotation preview, its PDF and the approval email attachment.
     */
    @AuraEnabled
    public static String getQuotationHtml(Id quoteId, Decimal gstRate) {
        return PgpQuotationHtml.body(getQuotation(quoteId, gstRate));
    }

    /** [USA] US / Canada quote PDFs can be generated only after approval (UFRS-38). */
    private static final Set<String> US_PDF_READY_STATUSES = new Set<String>{
        'Costing Pricing Approved', 'Presented to Customer', 'Customer Accepted'
    };

    /** Builds the quotation server-side and saves it as a PDF File on the Quote. */
    @AuraEnabled
    public static String generatePdfForQuote(Id quoteId, Decimal gstRate) {
        // UFRS-38: for US/Canada, the price quotation PDF is released only after approval.
        Quote g = [SELECT Region__c, Status FROM Quote WHERE Id = :quoteId WITH USER_MODE];
        if ((g.Region__c == 'US' || g.Region__c == 'Canada') && !US_PDF_READY_STATUSES.contains(g.Status)) {
            throw new AuraHandledException('The US quote PDF can be generated only after the quote is approved. Current status: ' + g.Status + '.');
        }
        return generatePdf(PgpQuotationHtml.document(getQuotation(quoteId, gstRate)), quoteId);
    }

    /**
     * File name with the quote version (21-Oct-2026): '<Quote Name> - Price Quotation <QuoteNumber>',
     * e.g. 'CQ Demo 4_Ver2 - Price Quotation 00000177'. Characters not allowed in file names become '-'.
     */
    @TestVisible
    private static String pdfFileName(Id quoteId) {
        List<Quote> rows = quoteId == null ? new List<Quote>() : [SELECT Name, QuoteNumber FROM Quote WHERE Id = :quoteId LIMIT 1];
        String name = rows.isEmpty() ? 'Price Quotation' : rows[0].Name + ' - Price Quotation ' + rows[0].QuoteNumber;
        name = name.replaceAll('[\\\\/:*?\"<>|]', '-').trim();
        return name.length() > 200 ? name.substring(0, 200) : name;
    }

    /**
     * Converts the rendered quotation HTML to a PDF, stores it as a File and
     * links it to the Quote. Returns the ContentDocumentId so the LWC can
     * download it through /sfc/servlet.shepherd/document/download/{id}.
     */
    @AuraEnabled
    public static String generatePdf(String htmlContent, Id quoteId) {
        try {
            if (String.isBlank(htmlContent)) {
                throw new AuraHandledException('Nothing to export.');
            }
            String fileName = pdfFileName(quoteId);
            ContentVersion cv = new ContentVersion(
                Title          = fileName,
                PathOnClient   = fileName + '.pdf',
                VersionData    = Blob.toPdf(htmlContent),
                IsMajorVersion = true
            );
            insert cv;

            Id docId = [
                SELECT ContentDocumentId FROM ContentVersion WHERE Id = :cv.Id LIMIT 1
            ].ContentDocumentId;

            if (quoteId != null) {
                insert new ContentDocumentLink(
                    ContentDocumentId = docId,
                    LinkedEntityId    = quoteId,
                    ShareType         = 'V',
                    Visibility        = 'AllUsers'
                );
            }
            return docId;
        } catch (AuraHandledException e) {
            throw e;
        } catch (Exception e) {
            throw new AuraHandledException('Error generating PDF: ' + e.getMessage());
        }
    }
}