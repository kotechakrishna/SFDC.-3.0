/**
 * Backs the "Configure Quote" quick action (configureQuote LWC).
 *
 * The screen asks for fields by API path (e.g. 'Product2.Neck_Finish__c'). Paths are
 * resolved with PgpSchemaUtil against the schema and the user's field access. Paths that
 * do not exist yet (fields still to be created) or are not readable are left out of the
 * query and returned as missing, and the screen shows them as static placeholders.
 * Creating the field later is enough to bind it - no code change.
 *
 * Which fields are editable is decided on the client (pgpQuoteFieldAccess) and capped
 * here by field-level security: every read and write runs in USER_MODE.
 *
 * MOQ tiers are modelled the way the org already works: one QuoteLineItem per
 * (product, quantity), with Is_Primary__c marking the selected tier
 * (QuoteLineItemTriggerHandler un-marks the siblings).
 */
public with sharing class ConfigureQuoteController {

    /** Default quantity of MOQ 1 (MOM 14-Oct-2026: quantities no longer need to be multiples of it). */
    public static final Integer MOQ_STEP = 1000;
    /** Maximum MOQ tiers (quote lines) per product on one quote. */
    public static final Integer MAX_MOQ_TIERS = 4;   // MOM 14-Oct-2026: 4 MOQs per product (same as the screen)

    public class ConfigData {
        @AuraEnabled public Quote quote;
        @AuraEnabled public List<QuoteLineItem> lines;
        /** Requested paths that are not in the org or not readable by this user. */
        @AuraEnabled public List<String> missingQuoteFields;
        @AuraEnabled public List<String> missingLineFields;
        /** Requested direct fields this user can update (field-level security). */
        @AuraEnabled public List<String> editableQuoteFields;
        @AuraEnabled public List<String> editableLineFields;
        /** MOQ rules, so the screen validates with the same values the server enforces. */
        @AuraEnabled public Integer moqStep = MOQ_STEP;
        @AuraEnabled public Integer maxMoqTiers = MAX_MOQ_TIERS;
        /** Tax / tariff defaults for the customer country (Quote_Tax_Setting__mdt, 28-Oct-2026). */
        @AuraEnabled public QuoteTaxSettings.Setting taxSetting;
        // UFRS-25/33/48: pallet & pack options per product (from Unit of Measure), keyed by Product Id.
        @AuraEnabled public Map<String, ProductPackingService.Packing> packing;
    }

    @AuraEnabled
    public static ConfigData getQuoteConfig(Id quoteId, List<String> quoteFields, List<String> lineFields) {
        if (quoteId == null) {
            throw PgpSchemaUtil.auraError('Quote Id is required.');
        }
        ConfigData data = new ConfigData();
        data.missingQuoteFields = new List<String>();
        data.missingLineFields = new List<String>();
        Map<String, Object> binds = new Map<String, Object>{ 'quoteId' => quoteId };

        Set<String> qFields = PgpSchemaUtil.resolvePaths(Quote.SObjectType, quoteFields, data.missingQuoteFields);
        qFields.add('Id');
        List<Quote> quotes = Database.queryWithBinds(
            'SELECT ' + String.join(new List<String>(qFields), ', ') + ' FROM Quote WHERE Id = :quoteId',
            binds,
            AccessLevel.USER_MODE
        );
        if (quotes.isEmpty()) {
            throw PgpSchemaUtil.auraError('Quote not found or not accessible.');
        }
        data.quote = quotes[0];

        Set<String> lFields = PgpSchemaUtil.resolvePaths(QuoteLineItem.SObjectType, lineFields, data.missingLineFields);
        lFields.addAll(new Set<String>{ 'Id', 'Product2Id', 'Product2.Name', 'Quantity' });
        data.lines = Database.queryWithBinds(
            'SELECT ' + String.join(new List<String>(lFields), ', ') +
            ' FROM QuoteLineItem WHERE QuoteId = :quoteId ORDER BY LineNumber',
            binds,
            AccessLevel.USER_MODE
        );

        data.editableQuoteFields = PgpSchemaUtil.updateableFields(Quote.SObjectType, qFields);
        data.editableLineFields = PgpSchemaUtil.updateableFields(QuoteLineItem.SObjectType, lFields);
        data.taxSetting = QuoteTaxSettings.forQuote(quoteId);

        // UFRS-25/33/48: pallet & pack options from each line product's Unit of Measure rows.
        Set<Id> productIds = new Set<Id>();
        for (QuoteLineItem li : data.lines) {
            if (li.Product2Id != null) { productIds.add(li.Product2Id); }
        }
        data.packing = ProductPackingService.getPacking(productIds);
        return data;
    }

    /** Quote Line Pricing records (decoration + MOQ columns) - see ConfigureQuotePricingService. */
    @AuraEnabled
    public static ConfigureQuotePricingService.PricingData getPricing(Id quoteId, List<String> pricingFields) {
        if (quoteId == null) {
            throw PgpSchemaUtil.auraError('Quote Id is required.');
        }
        return ConfigureQuotePricingService.load(quoteId, pricingFields);
    }

    /** saveConfiguration plus Quote Line Pricing changes (JSON), all in one transaction. */
    @AuraEnabled
    public static void saveConfigurationWithPricing(Id quoteId, Quote quoteChanges, List<QuoteLineItem> lines, String pricingJson) {
        Savepoint sp = Database.setSavepoint();
        try {
            saveConfiguration(quoteId, quoteChanges, lines);
            ConfigureQuotePricingService.apply(quoteId, pricingJson);
        } catch (AuraHandledException e) {
            Database.rollback(sp);
            throw e;
        } catch (Exception e) {
            Database.rollback(sp);
            throw PgpSchemaUtil.auraError(e);
        }
    }

    /**
     * Saves quote-header and line edits in one transaction. `quoteChanges` may be null.
     * Every line must belong to the quote.
     */
    @AuraEnabled
    public static void saveConfiguration(Id quoteId, Quote quoteChanges, List<QuoteLineItem> lines) {
        if (quoteChanges != null && quoteChanges.Id != quoteId) {
            throw PgpSchemaUtil.auraError('Quote changes do not match this quote.');
        }
        List<QuoteLineItem> lineList = lines == null ? new List<QuoteLineItem>() : lines;
        Set<Id> ids = new Set<Id>();
        for (QuoteLineItem line : lineList) {
            if (line.Id == null) {
                throw PgpSchemaUtil.auraError('Every line to save needs an Id.');
            }
            ids.add(line.Id);
        }
        if (!ids.isEmpty()) {
            Integer owned = [SELECT COUNT() FROM QuoteLineItem WHERE QuoteId = :quoteId AND Id IN :ids WITH USER_MODE];
            if (owned != ids.size()) {
                throw PgpSchemaUtil.auraError('One or more line items do not belong to this quote.');
            }
        }
        Savepoint sp = Database.setSavepoint();
        try {
            if (quoteChanges != null) {
                update as user quoteChanges;
            }
            if (!lineList.isEmpty()) {
                update as user lineList;
            }
        } catch (Exception e) {
            Database.rollback(sp);
            throw PgpSchemaUtil.auraError(e);
        }
    }


    /**
     * Approvers the quote will be sent to (from the approver matrix) - shown in the Submit Quote dialog.
     */
    @AuraEnabled
    public static QuoteApproverService.Approvers getQuoteApprovers(Id quoteId) {
        return QuoteApproverService.resolve(quoteId);
    }

    /** HTML of the approval request email (shown as a preview in the Submit for Approval dialog). */
    @AuraEnabled(cacheable=false)
    public static String getApprovalEmailPreview(Id quoteId) {
        if (quoteId == null) {
            throw PgpSchemaUtil.auraError('No quote was provided.');
        }
        PageReference pr = Page.QuoteApprovalEmailPreview;
        pr.getParameters().put('id', quoteId);
        try {
            return Test.isRunningTest() ? '<div>Approval email preview</div>' : pr.getContent().toString();
        } catch (Exception e) {
            throw PgpSchemaUtil.auraError('The approval email preview could not be built: ' + e.getMessage());
        }
    }

    /**
     * Submit Quote from the Configure Quote screen (21-Oct-2026; approvers from the matrix 28-Oct-2026):
     * fills LOB Approver 1 / 2 from the approver matrix (LOB + customer country), moves the quote to
     * "Approval required" and submits it to Quote_Approval in one transaction - the step sends the
     * request (and the approval email with Approve / Reject buttons) to both approvers; the first
     * response decides. If no approver is maintained or the submission is refused, nothing is saved.
     *
     * @return the quote status after submission (normally "Under Review")
     */
    @AuraEnabled
    public static String submitForApproval(Id quoteId) {
        Quote q = [SELECT Id, Status FROM Quote WHERE Id = :quoteId WITH USER_MODE];
        if (q.Status != 'Draft' && q.Status != 'Approval required') {
            throw PgpSchemaUtil.auraError('Only a Draft quote can be submitted. Current status: ' + q.Status + '.');
        }
        if (![SELECT Id FROM ProcessInstance WHERE TargetObjectId = :quoteId AND Status = 'Pending' LIMIT 1].isEmpty()) {
            throw PgpSchemaUtil.auraError('This quote is already waiting for approval.');
        }
        Savepoint sp = Database.setSavepoint();
        try {
            QuoteApproverService.Approvers approvers = QuoteApproverService.assign(quoteId);
            if (approvers.found != true) {
                throw PgpSchemaUtil.auraError(approvers.message);
            }
            if (q.Status == 'Draft') {
                q.Status = 'Approval required';
                update as user q;
            }
            Approval.ProcessSubmitRequest req = new Approval.ProcessSubmitRequest();
            req.setObjectId(quoteId);
            Approval.ProcessResult res = Approval.process(req);
            if (!res.isSuccess()) {
                Database.rollback(sp);
                throw PgpSchemaUtil.auraError('The quote could not be submitted: ' + res.getErrors()[0].getMessage());
            }
            return [SELECT Status FROM Quote WHERE Id = :quoteId].Status;
        } catch (AuraHandledException e) {
            Database.rollback(sp);
            throw e;
        } catch (Exception e) {
            Database.rollback(sp);
            throw PgpSchemaUtil.auraError(e instanceof DmlException ? ((DmlException) e).getDmlMessage(0) : e.getMessage());
        }
    }
    /**
     * Adds an MOQ tier: a copy of an existing line of the same product with a new quantity.
     * Rules: the quantity is a whole number, tiers only ascend (greater than the
     * product's highest tier), and a product has at most MAX_MOQ_TIERS tiers.
     */
    @AuraEnabled
    public static Id addMoqTier(Id sourceLineId, Decimal quantity) {
        if (quantity == null || quantity <= 0) {
            throw PgpSchemaUtil.auraError('Enter a quantity greater than zero.');
        }
        if (quantity != quantity.round(System.RoundingMode.DOWN)) {
            throw PgpSchemaUtil.auraError('MOQ must be a whole number of pieces.');
        }
        QuoteLineItem src = [
            SELECT QuoteId, PricebookEntryId, Product2Id, UnitPrice, Discount,
                   Plant__c, Pallet_Type__c, Cost_Price_Per_1000_Pieces__c, Sales_Price__c,
                   Pallet_Charge__c, Shipping_point__c, Storage_location__c, Sort__c,
                   Pallet_UOM__c, Qty_Per_Pallet__c, Pallets_Per_Container__c
            FROM QuoteLineItem
            WHERE Id = :sourceLineId
            WITH USER_MODE
        ];
        // A new tier is a new line; Salesforce rejects lines whose price book entry is inactive.
        PricebookEntry pbe = [
            SELECT IsActive, Product2.Name, Pricebook2.Name FROM PricebookEntry
            WHERE Id = :src.PricebookEntryId
            WITH USER_MODE
        ];
        if (!pbe.IsActive) {
            throw PgpSchemaUtil.auraError(
                'Cannot add an MOQ tier: "' + pbe.Product2.Name + '" is not active in the price book "' +
                pbe.Pricebook2.Name + '". Ask your Salesforce admin to activate the product and its price book entry.'
            );
        }
        AggregateResult tiers = [
            SELECT MAX(Quantity) q, COUNT(Id) n FROM QuoteLineItem
            WHERE QuoteId = :src.QuoteId AND Product2Id = :src.Product2Id
        ][0];
        Decimal highest = (Decimal) tiers.get('q');
        if ((Integer) tiers.get('n') >= MAX_MOQ_TIERS) {
            throw PgpSchemaUtil.auraError('This product already has the maximum of ' + MAX_MOQ_TIERS + ' MOQ tiers.');
        }
        if (highest != null && quantity <= highest) {
            throw PgpSchemaUtil.auraError(
                'New MOQ must be greater than the highest existing tier (' + highest.format() + ').'
            );
        }
        QuoteLineItem tier = src.clone(false, true);
        tier.Quantity = quantity;
        try {
            insert as user tier;
        } catch (DmlException e) {
            throw PgpSchemaUtil.auraError(e);
        }
        return tier.Id;
    }

    /** Removes an MOQ tier. The last line of a product cannot be removed here. */
    @AuraEnabled
    public static void deleteMoqTier(Id lineId) {
        QuoteLineItem line = [SELECT QuoteId, Product2Id FROM QuoteLineItem WHERE Id = :lineId WITH USER_MODE];
        Integer siblings = [
            SELECT COUNT() FROM QuoteLineItem
            WHERE QuoteId = :line.QuoteId AND Product2Id = :line.Product2Id
        ];
        if (siblings <= 1) {
            throw PgpSchemaUtil.auraError('This is the only tier for the product. Use Edit Products to remove the product.');
        }
        try {
            delete as user line;
        } catch (DmlException e) {
            throw PgpSchemaUtil.auraError(e);
        }
    }
}