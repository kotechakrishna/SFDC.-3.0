/**
 * [NEW - Configure Quote][USA] Save + context handler for the US quote screen (c/pgpUsQuote).
 *
 * Persists the editable Quote header fields, the single material line's US fields, AND the MOQ
 * grid, reusing the India tier model: each MOQ tier is a Quote_Line_Pricing__c record
 * (Is_MOQ__c = true) on the quote's first material QuoteLineItem - the same records the US PDF
 * (PgpQuotationHtml.usBody) reads.
 *
 * getUsContext supplies the line / product / competitor data the screen needs for its
 * calculations (pallets-per-release, containers, delivered/landed price, price-per-ton), since
 * the LWC's getRecord only loads Quote-level fields.
 */
public with sharing class PgpUsQuoteController {

    /** BA review #13.6 (04-Dec-2026): statuses in which the US screen may change the quote. */
    @TestVisible
    private static final Set<String> EDITABLE_STATUSES = new Set<String>{ 'Draft', 'Approval required', 'Costing Pricing Rejected' };

    // Line (QuoteLineItem) fields the US screen reads and/or writes.
    private static final List<String> LINE_FIELDS = new List<String>{
        'Qty_Per_Pallet__c', 'Pallets_Per_Container__c', 'Pieces_Per_Pack__c', 'Pallet_Height_In__c',
        'Pallet_UOM__c',
        'Freight_Per_Container__c', 'Customer_Part_Number__c', 'Pallet_Pricing_Method__c',
        'Tariff_Recovery__c', 'Tariff_Percentage__c', 'Tariff_Entry_Mode__c', 'Tariff_Value_Per_M__c',
        'Glass_Tooling__c', 'Pallet_Charges__c',
        'Cost_Price_Per_1000_Pieces__c', 'Ref_Material_Number__c', 'Carton_Artwork__c',
        'Pallet_Type__c', 'Customer_Part_Description__c', 'OpportunityLineItemId'
    };

    // Product2 attributes shown on the glass/mold card (read-only, from the material master).
    private static final List<String> PRODUCT_FIELDS = new List<String>{
        'ProductCode', 'Name', 'Drawing_No__c', 'MRN_No__c', 'Packaging_Style__c',
        'Glass_Type__c', 'Glass_Colour__c', 'Sort_Code__c', 'External_Treatment__c',
        'Internal_Treatment__c', 'Neck_Finish__c', 'Fire_Polish__c', 'Weight__c',
        'Capacity__c', 'Height__c', 'Diameter__c', 'Shape__c'
    };

    /**
     * Line + product + competitor context for the screen's calculations and read-only displays.
     * Returns null-safe maps; empty line map when the quote has no material line yet.
     */
    @AuraEnabled(cacheable=false)
    public static Map<String, Object> getUsContext(Id quoteId) {
        Map<String, Object> out = new Map<String, Object>{
            'line' => new Map<String, Object>(),
            'product' => new Map<String, Object>(),
            'competitor' => new Map<String, Object>()
        };
        if (quoteId == null) {
            return out;
        }

        String lineSoql = 'SELECT Id, Product2Id, ' + String.join(LINE_FIELDS, ', ')
            + ' FROM QuoteLineItem WHERE QuoteId = :quoteId WITH USER_MODE ORDER BY LineNumber LIMIT 1';
        List<QuoteLineItem> lines = Database.query(lineSoql);
        if (!lines.isEmpty()) {
            QuoteLineItem li = lines[0];
            Map<String, Object> lm = new Map<String, Object>{ 'Id' => li.Id };
            for (String f : LINE_FIELDS) {
                lm.put(f, li.get(f));
            }
            out.put('line', lm);

            if (li.Product2Id != null) {
                String prodSoql = 'SELECT ' + String.join(PRODUCT_FIELDS, ', ')
                    + ' FROM Product2 WHERE Id = :pid WITH USER_MODE LIMIT 1';
                Id pid = li.Product2Id;
                List<Product2> prods = Database.query(prodSoql);
                if (!prods.isEmpty()) {
                    Map<String, Object> pm = new Map<String, Object>();
                    for (String f : PRODUCT_FIELDS) {
                        pm.put(f, prods[0].get(f));
                    }
                    out.put('product', pm);
                }

                // UFRS-25/33/48: pallet & pack options from the product's Unit of Measure rows
                // (PAL/5PL/PL*/PJ*, PLO excluded; pack = PAC else CAR). The screen reads this to
                // populate the Packing Pallet dropdown and default Qty per pallet / Pieces per pack / height.
                out.put('packing', ProductPackingService.getPacking(new Set<Id>{ li.Product2Id }));
            }

            // UFRS-33/28: pallet type & charge carry forward from the Opportunity product
            if (li.OpportunityLineItemId != null) {
                for (OpportunityLineItem oli : [
                    SELECT Pallet_Type__c, Pallet_Charge__c FROM OpportunityLineItem
                    WHERE Id = :li.OpportunityLineItemId WITH USER_MODE LIMIT 1
                ]) {
                    lm.put('defaultPalletType', oli.Pallet_Type__c);
                    lm.put('defaultPalletCharge', oli.Pallet_Charge__c);
                }
            }
        }

        // Competitor (from the Quote lookup -> Opportunity_Competitor__c -> master competitor name)
        for (Quote q : [
            SELECT Competitor__c, Competitor__r.Competitor_Name__c, Competitor__r.Country_of_Bottle_Origin__c,
                   Competitor__r.Competitor_bottle_price__c
            FROM Quote WHERE Id = :quoteId WITH USER_MODE LIMIT 1
        ]) {
            if (q.Competitor__c != null) {
                out.put('competitor', new Map<String, Object>{
                    'id' => q.Competitor__c,
                    'name' => q.Competitor__r.Competitor_Name__c,
                    'origin' => q.Competitor__r.Country_of_Bottle_Origin__c,
                    'price' => q.Competitor__r.Competitor_bottle_price__c
                });
            }
        }
        return out;
    }

    /**
     * [UFRS-37] Previous quotes/prices for the same material and customer:
     * approved/sent/accepted Quote_Line_Pricing__c tiers for the same product & account,
     * excluding this quote and its revision chain (last 5 quotes). Runs with the user's sharing.
     * (SAP invoice history from SAP_Sales_Register__c was removed 02-Dec-2026 - see change log.)
     */
    @AuraEnabled(cacheable=false)
    public static Map<String, Object> getPriorQuotes(Id quoteId) {
        Map<String, Object> out = new Map<String, Object>{
            'quotes' => new List<Object>()
        };
        if (quoteId == null) {
            return out;
        }
        List<Quote> qs = [
            SELECT AccountId, Account.AccountNumber, Previous_Quote__c,
                   (SELECT Product2Id, Product2.ProductCode FROM QuoteLineItems ORDER BY LineNumber LIMIT 1)
            FROM Quote WHERE Id = :quoteId WITH USER_MODE LIMIT 1
        ];
        if (qs.isEmpty() || qs[0].QuoteLineItems.isEmpty() || qs[0].QuoteLineItems[0].Product2Id == null) {
            return out;
        }
        Quote q = qs[0];
        Id prodId = q.QuoteLineItems[0].Product2Id;
        String matnr = q.QuoteLineItems[0].Product2.ProductCode;

        // exclude this quote and its earlier versions (the Previous_Quote chain)
        Set<Id> excl = new Set<Id>{ quoteId };
        Id prev = q.Previous_Quote__c;
        Integer guard = 0;
        while (prev != null && guard < 25) {
            excl.add(prev);
            List<Quote> pq = [SELECT Previous_Quote__c FROM Quote WHERE Id = :prev LIMIT 1];
            prev = pq.isEmpty() ? null : pq[0].Previous_Quote__c;
            guard++;
        }

        List<Map<String, Object>> qrows = new List<Map<String, Object>>();
        Set<Id> seen = new Set<Id>();
        for (Quote_Line_Pricing__c p : [
            SELECT Quote__c, Quote__r.QuoteNumber, Quote__r.LastModifiedDate, Quote__r.Status,
                   MOQ_Quantity__c, Plain_Glass_Price__c
            FROM Quote_Line_Pricing__c
            WHERE Is_MOQ__c = true AND Quote_Line_Item__r.Product2Id = :prodId
                AND Quote__r.AccountId = :q.AccountId
                AND Quote__r.Status IN ('Costing Pricing Approved', 'Presented to Customer', 'Customer Accepted')
                AND Quote__c NOT IN :excl
            WITH USER_MODE
            ORDER BY Quote__r.LastModifiedDate DESC, MOQ_Number__c ASC
            LIMIT 100
        ]) {
            if (seen.size() >= 5 && !seen.contains(p.Quote__c)) {
                continue;
            }
            seen.add(p.Quote__c);
            qrows.add(new Map<String, Object>{
                'id' => p.Quote__c,
                'quoteNo' => p.Quote__r.QuoteNumber,
                'date' => p.Quote__r.LastModifiedDate,
                'status' => p.Quote__r.Status,
                'moq' => p.MOQ_Quantity__c,
                'priceM' => p.Plain_Glass_Price__c
            });
        }
        out.put('quotes', qrows);
        return out;
    }

    /**
     * [UFRS-31] Points Quote.Competitor__c at an Opportunity_Competitor__c the rep picked from this
     * opportunity's competitors. Quote.Competitor__c is a Lookup to Opportunity_Competitor__c, so the
     * id is written straight through — the Country of origin shown on the screen is derived from the
     * chosen record's Country_of_Bottle_Origin__c (never typed, never stored on the quote).
     */
    @AuraEnabled
    public static Id setCompetitor(Id quoteId, Id competitorId) {
        if (quoteId == null || competitorId == null) {
            throw new AuraHandledException('A quote and a competitor are required.');
        }
        if (!(competitorId.getSObjectType() == Opportunity_Competitor__c.SObjectType)) {
            throw new AuraHandledException('Pick a competitor from this opportunity.');
        }
        assertEditable(quoteId); // BA review #13.6
        try {
            update as user new Quote(Id = quoteId, Competitor__c = competitorId);
            return competitorId;
        } catch (DmlException e) {
            throw new AuraHandledException(e.getDmlMessage(0));
        } catch (Exception e) {
            throw new AuraHandledException(e.getMessage());
        }
    }

    /**
     * [UFRS-24] On submit of a US quote: when AQL = Customer, attach the account's "Customer AQL"
     * document (ContentVersion.ContentVersion__c = FileUploadController.DOC_TYPE_AQL) to the quote's
     * Files by linking the same ContentDocument (ShareType 'V'); no duplicate upload. Idempotent, and
     * best-effort — returns a short status message (null = nothing to do, so the screen stays quiet).
     */
    @AuraEnabled
    public static String attachCustomerAqlFile(Id quoteId) {
        if (quoteId == null) {
            return null;
        }
        List<Quote> qs = [SELECT AQL__c, AccountId FROM Quote WHERE Id = :quoteId WITH USER_MODE LIMIT 1];
        if (qs.isEmpty() || !'Customer'.equalsIgnoreCase(qs[0].AQL__c) || qs[0].AccountId == null) {
            return null; // AQL is PGP (or no account) — nothing to attach
        }
        Id accId = qs[0].AccountId;

        // the account's documents (ContentDocumentLink cannot be used in a semi-join)
        Set<Id> accDocIds = new Set<Id>();
        for (ContentDocumentLink link : [
            SELECT ContentDocumentId FROM ContentDocumentLink WHERE LinkedEntityId = :accId WITH SYSTEM_MODE
        ]) {
            accDocIds.add(link.ContentDocumentId);
        }
        if (accDocIds.isEmpty()) {
            return 'No "Customer AQL" document is on the account to attach.';
        }
        Id aqlDocId;
        for (ContentVersion cv : [
            SELECT ContentDocumentId FROM ContentVersion
            WHERE ContentDocumentId IN :accDocIds AND ContentVersion__c = :FileUploadController.DOC_TYPE_AQL
            WITH SYSTEM_MODE ORDER BY IsLatest DESC, CreatedDate DESC LIMIT 1
        ]) {
            aqlDocId = cv.ContentDocumentId;
        }
        if (aqlDocId == null) {
            return 'No "Customer AQL" document is on the account to attach.';
        }

        // already linked to this quote?
        for (ContentDocumentLink existing : [
            SELECT Id FROM ContentDocumentLink
            WHERE LinkedEntityId = :quoteId AND ContentDocumentId = :aqlDocId WITH SYSTEM_MODE LIMIT 1
        ]) {
            return 'Customer AQL document is already attached to this quote.';
        }
        try {
            insert new ContentDocumentLink(
                LinkedEntityId = quoteId, ContentDocumentId = aqlDocId, ShareType = 'V', Visibility = 'AllUsers'
            );
            return 'Customer AQL document attached to this quote.';
        } catch (Exception e) {
            return 'Could not attach the Customer AQL document: ' + e.getMessage();
        }
    }

    /** Active picklist options for the US screen's picklist fields, keyed by field API name. */
    @AuraEnabled(cacheable=true)
    public static Map<String, List<Map<String, String>>> getUsPicklists() {
        Map<String, List<String>> want = new Map<String, List<String>>{
            'Quote' => new List<String>{ 'AQL__c', 'Price_Valid_From__c', 'Packaging__c', 'Shipping_From__c', 'Inco_Term__c', 'Market_Segment__c', 'LoB__c' },
            'QuoteLineItem' => new List<String>{ 'Carton_Artwork__c', 'Pallet_Type__c', 'Pallet_Pricing_Method__c', 'Tariff_Recovery__c', 'Tariff_Entry_Mode__c', 'Plant__c' }
        };
        Map<String, List<Map<String, String>>> out = new Map<String, List<Map<String, String>>>();
        Map<String, Schema.SObjectType> g = Schema.getGlobalDescribe();
        for (String obj : want.keySet()) {
            Map<String, Schema.SObjectField> fm = g.get(obj).getDescribe().fields.getMap();
            for (String f : want.get(obj)) {
                if (!fm.containsKey(f.toLowerCase())) {
                    continue;
                }
                List<Map<String, String>> opts = new List<Map<String, String>>();
                for (Schema.PicklistEntry e : fm.get(f.toLowerCase()).getDescribe().getPicklistValues()) {
                    if (e.isActive()) {
                        opts.add(new Map<String, String>{ 'label' => e.getLabel(), 'value' => e.getValue() });
                    }
                }
                out.put(f, opts);
            }
        }
        return out;
    }

    /**
     * [UFRS-24/28/29] One-time header auto-population when the US screen opens: fills ONLY blank
     * fields, so a rep's later edits are never overwritten. Written in the controller (not a flow)
     * per the BA. Returns {field -> value} of what it set (empty when nothing was blank).
     *   - Annual_Quantity__c          <- Opportunity.Estimated_Annual_Volume__c
     *   - AQL__c                       <- Account.Customer_AQL__c (PGP when the account is blank too)
     *   - Inco_Location__c / Inco_Terms_Location_ID__c <- the opportunity's Sales Area defaults (UFRS-30)
     *   - CSR_US__c                    <- the 'UC - CSR' Partner Function for that Sales Area (partner name)
     *   - Sales_Org_US__c / Distribution_Channel_US__c <- the Sales Area's Sales Org / Distribution Channel
     *                                    [BA review 04-Dec-2026 #14 - were left blank until a segment head edited]
     *   - material line (BA review #13/#14): Pallet_UOM__c (when the product has exactly one pallet),
     *     Qty_Per_Pallet__c / Pallet_Height_In__c (from that pallet), Pieces_Per_Pack__c (PAC else CAR),
     *     Pallet_Type__c / Pallet_Charges__c (from the Opportunity product) - written to the record so they
     *     are stored data, not screen-only drafts that were lost when the rep submitted without saving.
     * Runs only while the quote is editable (Draft / Approval required / Rejected); approved or sent
     * quotes are never touched. Line keys in the result are prefixed 'QuoteLineItem.'.
     */
    @AuraEnabled
    public static Map<String, Object> ensureHeaderDefaults(Id quoteId) {
        Map<String, Object> wasSet = new Map<String, Object>();
        if (quoteId == null) {
            return wasSet;
        }
        List<Quote> qs = [
            SELECT Id, Status, Annual_Quantity__c, AQL__c, CSR_US__c, Inco_Location__c, Inco_Terms_Location_ID__c,
                   Sales_Org_US__c, Distribution_Channel_US__c,
                   Account.Customer_AQL__c,
                   Opportunity.Estimated_Annual_Volume__c, Opportunity.Sales_Area__c
            FROM Quote WHERE Id = :quoteId WITH USER_MODE LIMIT 1
        ];
        if (qs.isEmpty() || !EDITABLE_STATUSES.contains(qs[0].Status)) {
            return wasSet;
        }
        Quote q = qs[0];
        Quote upd = new Quote(Id = quoteId);
        try {
            applyLineDefaults(quoteId, wasSet);
        } catch (Exception e) {
            // line defaults are best-effort: a line-level access issue must never block the header defaults
            System.debug(LoggingLevel.WARN, 'US line defaults skipped: ' + e.getMessage());
        }

        // Annual quantity from the opportunity's estimated annual volume
        if (q.Annual_Quantity__c == null && q.Opportunity != null && q.Opportunity.Estimated_Annual_Volume__c != null) {
            upd.Annual_Quantity__c = q.Opportunity.Estimated_Annual_Volume__c;
            wasSet.put('Annual_Quantity__c', q.Opportunity.Estimated_Annual_Volume__c);
        }

        // AQL defaults from the quote's own account (PGP when blank); never looks at the parent Entity
        if (String.isBlank(q.AQL__c)) {
            String aql = (q.Account != null && String.isNotBlank(q.Account.Customer_AQL__c)) ? q.Account.Customer_AQL__c : 'PGP';
            upd.AQL__c = aql;
            wasSet.put('AQL__c', aql);
        }

        // Sales-Area-driven defaults: incoterm location (UFRS-30) and CSR (UFRS-29)
        Id salesAreaId = (q.Opportunity != null) ? q.Opportunity.Sales_Area__c : null;
        if (salesAreaId != null) {
            if (String.isBlank(q.Inco_Location__c) || String.isBlank(q.Inco_Terms_Location_ID__c)
                    || String.isBlank(q.Sales_Org_US__c) || String.isBlank(q.Distribution_Channel_US__c)) {
                for (Sales_Area__c sa : [
                    SELECT Incoterm_Location__c, Inco_Terms_Location_ID_1__c, Sales_Org__c, Distribution_Channel__c
                    FROM Sales_Area__c WHERE Id = :salesAreaId WITH USER_MODE LIMIT 1
                ]) {
                    if (String.isBlank(q.Inco_Location__c) && String.isNotBlank(sa.Incoterm_Location__c)) {
                        upd.Inco_Location__c = sa.Incoterm_Location__c;
                        wasSet.put('Inco_Location__c', sa.Incoterm_Location__c);
                    }
                    if (String.isBlank(q.Inco_Terms_Location_ID__c) && String.isNotBlank(sa.Inco_Terms_Location_ID_1__c)) {
                        upd.Inco_Terms_Location_ID__c = sa.Inco_Terms_Location_ID_1__c;
                        wasSet.put('Inco_Terms_Location_ID__c', sa.Inco_Terms_Location_ID_1__c);
                    }
                    // BA review #14: Sales org / Dist. channel come from the Sales Area (SAP codes)
                    if (String.isBlank(q.Sales_Org_US__c) && String.isNotBlank(sa.Sales_Org__c)) {
                        upd.Sales_Org_US__c = sa.Sales_Org__c;
                        wasSet.put('Sales_Org_US__c', sa.Sales_Org__c);
                    }
                    if (String.isBlank(q.Distribution_Channel_US__c) && String.isNotBlank(sa.Distribution_Channel__c)) {
                        upd.Distribution_Channel_US__c = sa.Distribution_Channel__c;
                        wasSet.put('Distribution_Channel_US__c', sa.Distribution_Channel__c);
                    }
                }
            }
            if (String.isBlank(q.CSR_US__c)) {
                // 'UC - CSR' partner function (value 'UC') for this Sales Area -> the partner account's name
                for (Partner_Function__c pf : [
                    SELECT Business_Partner__r.Name FROM Partner_Function__c
                    WHERE Partner_Function__c = 'UC' AND Sales_Area__c = :salesAreaId AND Business_Partner__c != null
                    WITH USER_MODE ORDER BY LastModifiedDate DESC LIMIT 1
                ]) {
                    if (String.isNotBlank(pf.Business_Partner__r.Name)) {
                        upd.CSR_US__c = pf.Business_Partner__r.Name;
                        wasSet.put('CSR_US__c', pf.Business_Partner__r.Name);
                    }
                }
            }
        }

        if (upd.getPopulatedFieldsAsMap().size() > 1) { // more than just the Id
            update as user upd;
        }
        return wasSet;
    }

    /**
     * BA review #13/#14: stores the material line's packing + pallet defaults on the record (blank fields
     * only). Keys added to wasSet as 'QuoteLineItem.<field>'.
     */
    private static void applyLineDefaults(Id quoteId, Map<String, Object> wasSet) {
        List<QuoteLineItem> lines = [
            SELECT Id, Product2Id, OpportunityLineItemId, Pallet_UOM__c, Qty_Per_Pallet__c, Pieces_Per_Pack__c,
                   Pallet_Height_In__c, Pallet_Type__c, Pallet_Charges__c
            FROM QuoteLineItem WHERE QuoteId = :quoteId WITH USER_MODE ORDER BY LineNumber LIMIT 1
        ];
        if (lines.isEmpty()) {
            return;
        }
        QuoteLineItem li = lines[0];
        QuoteLineItem upd = new QuoteLineItem(Id = li.Id);

        // packing from the product's Unit of Measure rows
        if (li.Product2Id != null) {
            ProductPackingService.Packing pk = ProductPackingService.getPacking(new Set<Id>{ li.Product2Id }).get(li.Product2Id);
            if (pk != null) {
                String code = li.Pallet_UOM__c;
                if (String.isBlank(code) && pk.pallets.size() == 1) {
                    code = pk.pallets[0].code;
                    upd.Pallet_UOM__c = code;
                    wasSet.put('QuoteLineItem.Pallet_UOM__c', code);
                }
                ProductPackingService.Pallet pal;
                for (ProductPackingService.Pallet p : pk.pallets) {
                    if (p.code == code) {
                        pal = p;
                    }
                }
                if (pal != null && li.Qty_Per_Pallet__c == null && pal.pieces != null) {
                    upd.Qty_Per_Pallet__c = pal.pieces;
                    wasSet.put('QuoteLineItem.Qty_Per_Pallet__c', pal.pieces);
                }
                if (pal != null && li.Pallet_Height_In__c == null && pal.height != null) {
                    Decimal inches = toInches(pal.height, pal.heightUnit);
                    upd.Pallet_Height_In__c = inches;
                    wasSet.put('QuoteLineItem.Pallet_Height_In__c', inches);
                }
                if (li.Pieces_Per_Pack__c == null && pk.piecesPerPack != null) {
                    upd.Pieces_Per_Pack__c = pk.piecesPerPack;
                    wasSet.put('QuoteLineItem.Pieces_Per_Pack__c', pk.piecesPerPack);
                }
            }
        }

        // pallet type & charge chosen on the Opportunity product (were loaded but never shown)
        if (li.OpportunityLineItemId != null && (String.isBlank(li.Pallet_Type__c) || li.Pallet_Charges__c == null)) {
            for (OpportunityLineItem oli : [
                SELECT Pallet_Type__c, Pallet_Charge__c FROM OpportunityLineItem
                WHERE Id = :li.OpportunityLineItemId WITH USER_MODE LIMIT 1
            ]) {
                if (String.isBlank(li.Pallet_Type__c) && String.isNotBlank(oli.Pallet_Type__c)) {
                    upd.Pallet_Type__c = oli.Pallet_Type__c;
                    wasSet.put('QuoteLineItem.Pallet_Type__c', oli.Pallet_Type__c);
                }
                if (li.Pallet_Charges__c == null && oli.Pallet_Charge__c != null) {
                    upd.Pallet_Charges__c = oli.Pallet_Charge__c;
                    wasSet.put('QuoteLineItem.Pallet_Charges__c', oli.Pallet_Charge__c);
                }
            }
        }
        if (upd.getPopulatedFieldsAsMap().size() > 1) {
            update as user upd;
        }
    }

    /** A dimension converted to inches by its unit (1 decimal); unknown unit = already inches. */
    @TestVisible
    private static Decimal toInches(Decimal value, String unit) {
        if (value == null) {
            return null;
        }
        String u = String.isBlank(unit) ? '' : unit.toUpperCase();
        Decimal inches = value;
        if (u == 'MM') { inches = value / 25.4; }
        else if (u == 'CM') { inches = value / 2.54; }
        else if (u == 'M') { inches = value * 39.3701; }
        else if (u == 'FT') { inches = value * 12; }
        return inches.setScale(1, System.RoundingMode.HALF_UP);
    }

    /**
     * BA review #13.6: the US screen edits a quote only while it is Draft / Approval required / Rejected.
     * Approved, under-review or sent quotes are read-only (a revision is needed to change prices).
     */
    private static void assertEditable(Id quoteId) {
        for (Quote q : [SELECT Status FROM Quote WHERE Id = :quoteId WITH USER_MODE LIMIT 1]) {
            if (!EDITABLE_STATUSES.contains(q.Status)) {
                throw auraErr('This quote is "' + q.Status + '" and can no longer be edited. Create a revision to change it.');
            }
        }
    }

    /** AuraHandledException whose getMessage() returns the text (tests + nested catch blocks). */
    private static AuraHandledException auraErr(String msg) {
        AuraHandledException e = new AuraHandledException(msg);
        e.setMessage(msg);
        return e;
    }

    /**
     * BA review #14: options for the two US-screen lookups that were always empty.
     *   contacts    - contacts in the opportunity's Contact Roles that belong to the opportunity's
     *                 account (the same rule Quote_Before_Save enforces on submit), primary first
     *   priorQuotes - other quotes of the same account (excluding this quote and the quotes revised from it),
     *                 newest first, max 50 - linking one also feeds the previous-quotes exclusion
     * Each option is {value, label}. The quote's current value is always included.
     */
    @AuraEnabled(cacheable=false)
    public static Map<String, Object> getUsLookups(Id quoteId) {
        List<Map<String, String>> contacts = new List<Map<String, String>>();
        List<Map<String, String>> priors = new List<Map<String, String>>();
        List<Map<String, String>> comps = new List<Map<String, String>>();
        Map<String, Object> out = new Map<String, Object>{ 'contacts' => contacts, 'priorQuotes' => priors, 'competitors' => comps };
        if (quoteId == null) {
            return out;
        }
        List<Quote> qs = [
            SELECT OpportunityId, AccountId, ContactId, Contact.Name, Previous_Quote__c,
                   Previous_Quote__r.QuoteNumber, Previous_Quote__r.Name, Previous_Quote__r.Status
            FROM Quote WHERE Id = :quoteId WITH USER_MODE LIMIT 1
        ];
        if (qs.isEmpty()) {
            return out;
        }
        Quote q = qs[0];

        Set<Id> seen = new Set<Id>();
        if (q.OpportunityId != null) {
            for (OpportunityContactRole r : [
                SELECT ContactId, Contact.Name, Role, IsPrimary FROM OpportunityContactRole
                WHERE OpportunityId = :q.OpportunityId AND Contact.AccountId = :q.AccountId
                WITH USER_MODE ORDER BY IsPrimary DESC, Contact.Name
            ]) {
                if (r.ContactId == null || !seen.add(r.ContactId)) {
                    continue;
                }
                String label = r.Contact.Name + (String.isNotBlank(r.Role) ? ' · ' + r.Role : '') + (r.IsPrimary ? ' (primary)' : '');
                contacts.add(new Map<String, String>{ 'value' => r.ContactId, 'label' => label });
            }
        }
        if (q.ContactId != null && !seen.contains(q.ContactId)) {
            contacts.add(new Map<String, String>{ 'value' => q.ContactId, 'label' => q.Contact.Name + ' (not a contact role)' });
        }

        // 04-Dec-2026 UAT: the opportunity's competitors as a plain picker (saved with the main Save)
        if (q.OpportunityId != null) {
            for (Opportunity_Competitor__c c : [
                SELECT Id, Competitor_Name__c, Country_of_Bottle_Origin__c FROM Opportunity_Competitor__c
                WHERE Opportunity__c = :q.OpportunityId WITH USER_MODE ORDER BY CreatedDate LIMIT 100
            ]) {
                String label = String.valueOf(c.Competitor_Name__c)
                    + (String.isNotBlank(c.Country_of_Bottle_Origin__c) ? ' · ' + c.Country_of_Bottle_Origin__c : '');
                comps.add(new Map<String, String>{ 'value' => c.Id, 'label' => label });
            }
        }

        Set<Id> seenQ = new Set<Id>();
        if (q.AccountId != null) {
            for (Quote o : [
                SELECT Id, QuoteNumber, Name, Status FROM Quote
                WHERE AccountId = :q.AccountId AND Id != :quoteId AND (Previous_Quote__c = null OR Previous_Quote__c != :quoteId)
                WITH USER_MODE ORDER BY CreatedDate DESC LIMIT 50
            ]) {
                seenQ.add(o.Id);
                priors.add(new Map<String, String>{ 'value' => o.Id, 'label' => quoteLabel(o.QuoteNumber, o.Name, o.Status) });
            }
        }
        if (q.Previous_Quote__c != null && !seenQ.contains(q.Previous_Quote__c)) {
            priors.add(new Map<String, String>{
                'value' => q.Previous_Quote__c,
                'label' => quoteLabel(q.Previous_Quote__r.QuoteNumber, q.Previous_Quote__r.Name, q.Previous_Quote__r.Status)
            });
        }
        return out;
    }

    private static String quoteLabel(String num, String name, String status) {
        return num + ' · ' + name + (String.isNotBlank(status) ? ' (' + status + ')' : '');
    }

    /**
     * [UFRS-24] AQL document status for the screen banner. When AQL = Customer the account must have a
     * file typed "Customer AQL" (ContentVersion.ContentVersion__c = FileUploadController.DOC_TYPE_AQL),
     * the same rule the Account sync guard (AccountSapSyncCheck) enforces. Returns the file for a link.
     */
    @AuraEnabled(cacheable=false)
    public static Map<String, Object> getAqlStatus(Id quoteId) {
        Map<String, Object> out = new Map<String, Object>{
            'aql' => null, 'required' => false, 'hasFile' => false, 'fileId' => null, 'fileTitle' => null
        };
        if (quoteId == null) {
            return out;
        }
        List<Quote> qs = [SELECT AQL__c, AccountId FROM Quote WHERE Id = :quoteId WITH USER_MODE LIMIT 1];
        if (qs.isEmpty()) {
            return out;
        }
        out.put('aql', qs[0].AQL__c);
        Boolean required = 'Customer'.equalsIgnoreCase(qs[0].AQL__c);
        out.put('required', required);
        Id accId = qs[0].AccountId;
        if (accId == null) {
            return out;
        }
        // ContentDocumentLink cannot be used in a semi-join, so gather the account's docs first (same as the guard)
        Set<Id> docIds = new Set<Id>();
        for (ContentDocumentLink link : [
            SELECT ContentDocumentId FROM ContentDocumentLink WHERE LinkedEntityId = :accId WITH SYSTEM_MODE
        ]) {
            docIds.add(link.ContentDocumentId);
        }
        if (!docIds.isEmpty()) {
            for (ContentVersion cv : [
                SELECT ContentDocumentId, Title FROM ContentVersion
                WHERE ContentDocumentId IN :docIds AND ContentVersion__c = :FileUploadController.DOC_TYPE_AQL
                WITH SYSTEM_MODE ORDER BY IsLatest DESC, CreatedDate DESC LIMIT 1
            ]) {
                out.put('hasFile', true);
                out.put('fileId', cv.ContentDocumentId);
                out.put('fileTitle', cv.Title);
            }
        }
        return out;
    }

    /** Existing MOQ tiers on the quote's first line, for the screen to load into the grid. */
    @AuraEnabled(cacheable=false)
    public static List<Map<String, Object>> getUsMoq(Id quoteId) {
        List<Map<String, Object>> out = new List<Map<String, Object>>();
        for (Quote_Line_Pricing__c r : [
            SELECT MOQ_Quantity__c, Plain_Glass_Price__c, Pallets__c FROM Quote_Line_Pricing__c
            WHERE Quote__c = :quoteId AND Is_MOQ__c = true WITH USER_MODE ORDER BY MOQ_Number__c
        ]) {
            out.add(new Map<String, Object>{
                'moq' => r.MOQ_Quantity__c == null ? '' : String.valueOf(r.MOQ_Quantity__c.setScale(0)),
                'quoted' => r.Plain_Glass_Price__c == null ? '' : String.valueOf(r.Plain_Glass_Price__c),
                'pallets' => r.Pallets__c == null ? '' : String.valueOf(r.Pallets__c.setScale(0))
            });
        }
        return out;
    }

    /**
     * Saves Quote header fields, the material line's US fields, and the MOQ grid in one call.
     *  - header: writes Quote fields; if Annual_Quantity__c is set, writes it back to the Opportunity.
     *  - lineFields: writes the single material QuoteLineItem (type coercion done by the field's type).
     *  - tiers: MOQ rounded UP to whole pallets (when Qty/pallet known); rows upserted by MOQ number.
     * Refused (BA review #13.6) unless the quote is Draft / Approval required / Rejected.
     */
    @AuraEnabled
    public static String saveUsQuote(Id quoteId, Map<String, Object> headerFields,
                                     List<Map<String, Object>> tiers, Map<String, Object> lineFields) {
        if (quoteId == null) {
            throw auraErr('No Quote supplied.');
        }
        // BA review #13.6: approved / under review / sent quotes are read-only
        assertEditable(quoteId);
        if (headerFields != null && headerFields.get('Previous_Quote__c') != null
                && String.valueOf(headerFields.get('Previous_Quote__c')) == String.valueOf(quoteId)) {
            throw auraErr('A quote cannot be its own prior quote.');
        }
        Savepoint sp = Database.setSavepoint();
        try {
            // 1) header fields (+ annual-qty write-back to the opportunity)
            Id opportunityId;
            // Segment-head-only fields can be changed only by a user with the custom permission (UFRS-29)
            if (headerFields != null && !FeatureManagement.checkPermission('US_Quote_Segment_Head')) {
                for (String f : new List<String>{ 'CSR_US__c', 'Sales_Org_US__c', 'Distribution_Channel_US__c', 'Market_Segment__c', 'LoB__c' }) {
                    headerFields.remove(f);
                }
            }
            // 04-Dec-2026 UAT: competitor saves with the main Save. A brand-new competitor arrives as
            // _newCompetitorMasterId (+ _newCompetitorOrigin): it is added to the opportunity and linked here.
            if (headerFields != null) {
                Object newMaster = headerFields.remove('_newCompetitorMasterId');
                Object newOrigin = headerFields.remove('_newCompetitorOrigin');
                if (newMaster != null && String.isNotBlank(String.valueOf(newMaster))) {
                    Id oppId = oppIdFor(quoteId);
                    if (oppId == null) {
                        throw auraErr('This quote has no opportunity, so a competitor cannot be added.');
                    }
                    Opportunity_Competitor__c oc = new Opportunity_Competitor__c(
                        Opportunity__c = oppId,
                        Competitor__c = (Id) String.valueOf(newMaster),
                        Country_of_Bottle_Origin__c = newOrigin == null ? null : String.valueOf(newOrigin)
                    );
                    insert as user oc;
                    headerFields.put('Competitor__c', oc.Id);
                }
                Object compId = headerFields.get('Competitor__c');
                if (compId != null && ((Id) String.valueOf(compId)).getSObjectType() != Opportunity_Competitor__c.SObjectType) {
                    throw auraErr('Pick a competitor from this opportunity.');
                }
            }
            if (headerFields != null && !headerFields.isEmpty()) {
                Quote q = new Quote(Id = quoteId);
                for (String key : headerFields.keySet()) {
                    q.put(key, headerFields.get(key));
                }
                update as user q;

                if (headerFields.containsKey('Annual_Quantity__c') && headerFields.get('Annual_Quantity__c') != null) {
                    opportunityId = oppIdFor(quoteId);
                    if (opportunityId != null) {
                        update as user new Opportunity(
                            Id = opportunityId,
                            Estimated_Annual_Volume__c = dec(headerFields.get('Annual_Quantity__c'))
                        );
                    }
                }
            }

            // 2) the single material line's US fields
            Id lineId;
            Decimal qtyPerPallet;
            List<QuoteLineItem> lines = [
                SELECT Id, Qty_Per_Pallet__c FROM QuoteLineItem
                WHERE QuoteId = :quoteId WITH USER_MODE ORDER BY LineNumber LIMIT 1
            ];
            if (!lines.isEmpty()) {
                lineId = lines[0].Id;
                qtyPerPallet = lines[0].Qty_Per_Pallet__c;
                if (lineFields != null && !lineFields.isEmpty()) {
                    QuoteLineItem li = new QuoteLineItem(Id = lineId);
                    for (String key : lineFields.keySet()) {
                        li.put(key, lineFields.get(key));
                    }
                    update as user li;
                    if (lineFields.containsKey('Qty_Per_Pallet__c')) {
                        qtyPerPallet = dec(lineFields.get('Qty_Per_Pallet__c'));
                    }
                }
            }

            // 3) MOQ tiers
            Integer savedTiers = 0;
            if (tiers != null) {
                if (lineId == null) {
                    return 'Header saved. Add a material before saving MOQ prices.';
                }
                savedTiers = saveTiers(quoteId, lineId, tiers, qtyPerPallet);
            }
            // UFRS-24: warn (do not block) when AQL = Customer and no Customer AQL file is attached to the account
            String base = 'Saved' + (savedTiers > 0 ? (' with ' + savedTiers + ' MOQ tier(s).') : '.');
            Map<String, Object> aql = getAqlStatus(quoteId);
            if (aql.get('required') == true && aql.get('hasFile') == false) {
                base += ' Warning: AQL is Customer but no "Customer AQL" document is attached to the account — upload it before the quote goes out.';
            }
            return base;
        } catch (DmlException e) {
            Database.rollback(sp);
            throw new AuraHandledException(e.getDmlMessage(0));
        } catch (Exception e) {
            Database.rollback(sp);
            throw new AuraHandledException(e.getMessage());
        }
    }

    /** Upserts the MOQ tiers by MOQ number; rounds MOQ to whole pallets when Qty/pallet is known. */
    private static Integer saveTiers(Id quoteId, Id lineId, List<Map<String, Object>> tiers, Decimal qtyPerPallet) {
        Map<Decimal, Quote_Line_Pricing__c> existing = new Map<Decimal, Quote_Line_Pricing__c>();
        for (Quote_Line_Pricing__c r : [
            SELECT Id, MOQ_Number__c FROM Quote_Line_Pricing__c
            WHERE Quote__c = :quoteId AND Quote_Line_Item__c = :lineId AND Is_MOQ__c = true WITH USER_MODE
        ]) {
            existing.put(r.MOQ_Number__c, r);
        }

        List<Quote_Line_Pricing__c> toUpsert = new List<Quote_Line_Pricing__c>();
        Set<Decimal> kept = new Set<Decimal>();
        Integer n = 0;
        for (Map<String, Object> t : tiers) {
            Decimal moq = dec(t.get('moq'));
            if (moq == null || moq <= 0) {
                continue; // skip blank tiers
            }
            n++;
            Decimal pallets;
            if (qtyPerPallet != null && qtyPerPallet > 0) {
                // BA review #13.5: round UP to whole pallets - a quote never goes below the requested quantity
                pallets = (moq / qtyPerPallet).round(System.RoundingMode.CEILING);
                if (pallets < 1) {
                    pallets = 1;
                }
                moq = pallets * qtyPerPallet; // rounded piece quantity is what goes to SAP
            }
            Quote_Line_Pricing__c row = existing.containsKey((Decimal) n)
                ? new Quote_Line_Pricing__c(Id = existing.get((Decimal) n).Id)
                : new Quote_Line_Pricing__c(Quote__c = quoteId, Quote_Line_Item__c = lineId, Is_MOQ__c = true);
            row.MOQ_Number__c = n;
            row.MOQ_Quantity__c = moq;
            row.Plain_Glass_Price__c = dec(t.get('quoted')); // formula Total_Price__c rolls up
            row.Pallets__c = pallets;
            row.Is_Selected__c = (n == 1);
            toUpsert.add(row);
            kept.add((Decimal) n);
        }

        // remove tiers the user deleted from the grid
        List<Quote_Line_Pricing__c> toDelete = new List<Quote_Line_Pricing__c>();
        for (Decimal num : existing.keySet()) {
            if (!kept.contains(num)) {
                toDelete.add(existing.get(num));
            }
        }
        if (!toUpsert.isEmpty()) {
            upsert as user toUpsert;
        }
        if (!toDelete.isEmpty()) {
            delete as user toDelete;
        }
        return toUpsert.size();
    }

    private static Id oppIdFor(Id quoteId) {
        for (Quote q : [SELECT OpportunityId FROM Quote WHERE Id = :quoteId WITH USER_MODE LIMIT 1]) {
            return q.OpportunityId;
        }
        return null;
    }

    /** Parses a currency/number string like "25,000" or "$ 1,625.00" to a Decimal. */
    private static Decimal dec(Object raw) {
        if (raw == null) {
            return null;
        }
        if (raw instanceof Decimal) {
            return (Decimal) raw;
        }
        if (raw instanceof Integer || raw instanceof Long || raw instanceof Double) {
            return Decimal.valueOf(String.valueOf(raw));
        }
        String s = String.valueOf(raw).replaceAll('[^0-9.\\-]', '');
        if (String.isBlank(s)) {
            return null;
        }
        try {
            return Decimal.valueOf(s);
        } catch (Exception e) {
            return null;
        }
    }
}