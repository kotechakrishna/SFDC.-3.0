/**
 * Create Revision (Final Design Quote, 19-Oct-2026).
 *
 * When the customer asks for a material change on a presented quote, the quote is
 * closed as Customer Denied - Negotiation (the existing Quote After Save flow moves the
 * Opportunity to Negotiation / Commercial) and a new revision is created on the same
 * Opportunity with the header, every line item and every Quote_Line_Pricing__c record
 * copied. The new revision starts in Draft, points back with Previous_Quote__c, gets
 * Revision_Number__c + 1 and becomes the synced quote (after commit), so the Opportunity
 * products and the Order follow the latest revision.
 */
public with sharing class QuoteRevisionService {

    public static final String STATUS_PRESENTED = 'Presented to Customer';
    public static final String STATUS_DENIED    = 'Customer Denied';
    public static final String STATUS_DRAFT     = 'Draft';
    public static final String REASON_NEGOTIATION = 'Negotiation';

    /** Quote fields that are reset (or set by the service) instead of copied. */
    private static final Set<String> QUOTE_SKIP = new Set<String>{
        'name', 'status', 'expirationdate', 'description', 'fetch_quote_price__c',
        'quote_rejected_reason__c', 'quote_denied_reason__c', 'opportunity_lost_reason__c',
        'previous_quote__c', 'revision_number__c',
        // approval / customer dates belong to the old revision (19-Oct-2026)
        'submitted_on__c', 'approved_on__c', 'approved_by__c', 'rejected_on__c', 'rejected_by__c',
        'presented_on__c', 'customer_response_on__c'
    };
    /** Line fields not copied (the parent and the product come from QuoteId / PricebookEntryId). */
    private static final Set<String> LINE_SKIP = new Set<String>{ 'quoteid', 'product2id', 'opportunitylineitemid' };
    private static final Set<String> PRICING_SKIP = new Set<String>{ 'quote__c', 'quote_line_item__c' };

    public class RevisionInfo {
        @AuraEnabled public Boolean eligible { get; set; }
        @AuraEnabled public String reason { get; set; }
        @AuraEnabled public String quoteName { get; set; }
        @AuraEnabled public Integer revision { get; set; }
        @AuraEnabled public String nextName { get; set; }
        @AuraEnabled public Integer lineCount { get; set; }
    }

    /** What the Create Revision dialog shows: whether a revision is allowed and what it will be called. */
    @AuraEnabled
    public static RevisionInfo getRevisionInfo(Id quoteId) {
        Quote q = loadQuote(quoteId);
        RevisionInfo info = new RevisionInfo();
        info.quoteName = q.Name;
        info.revision  = currentRevision(q);
        info.nextName  = nextName(q);
        info.lineCount = [SELECT COUNT() FROM QuoteLineItem WHERE QuoteId = :quoteId];
        info.reason    = ineligibleReason(q);
        info.eligible  = info.reason == null;
        return info;
    }

    /**
     * Creates the next revision and returns its Id.
     *
     * @param quoteId         the presented, synced quote
     * @param customerRequest what the customer asked for (stored in the new quote's Description)
     */
    @AuraEnabled
    public static Id createRevision(Id quoteId, String customerRequest) {
        Quote q = loadQuote(quoteId);
        String problem = ineligibleReason(q);
        if (problem != null) {
            throw new AuraHandledException(problem);
        }
        if (String.isBlank(customerRequest)) {
            throw new AuraHandledException('Enter what the customer asked for.');
        }
        Savepoint sp = Database.setSavepoint();
        try {
            // 1. close the presented quote; Quote After Save moves the Opportunity to Negotiation / Commercial
            update new Quote(Id = q.Id, Status = STATUS_DENIED, Quote_Denied_Reason__c = REASON_NEGOTIATION);
            // 2. copy header, lines and line pricing
            Id newId = copyQuote(q.Id, customerRequest);
            // 3. make the new revision the synced quote once this transaction has committed
            if (!Test.isRunningTest() || runSyncInTests) {
                System.enqueueJob(new SyncJob(q.OpportunityId, newId));
            }
            return newId;
        } catch (Exception e) {
            Database.rollback(sp);
            throw new AuraHandledException('Revision not created: ' + messageOf(e));
        }
    }

    @TestVisible
    private static Boolean runSyncInTests = false;

    /** Copies the quote, its lines and their pricing records into a new Draft revision. */
    @TestVisible
    private static Id copyQuote(Id quoteId, String customerRequest) {
        Set<String> srcFields = new Set<String>(createableFields(Quote.SObjectType, QUOTE_SKIP, true));
        srcFields.addAll(new List<String>{ 'Name', 'Revision_Number__c' });
        Quote src = (Quote) Database.query(
            'SELECT ' + String.join(new List<String>(srcFields), ',') + ' FROM Quote WHERE Id = :quoteId LIMIT 1');

        Quote copy = new Quote();
        for (String f : createableFields(Quote.SObjectType, QUOTE_SKIP, false)) {
            copy.put(f, src.get(f));
        }
        Integer rev = currentRevision(src) + 1;
        copy.Name               = nextName(src);
        copy.Status             = STATUS_DRAFT;
        copy.Description        = customerRequest;
        copy.Previous_Quote__c  = src.Id;
        copy.Revision_Number__c = rev;
        copy.put('Fetch_Quote_Price__c', 'Draft');
        insert copy;

        // lines (UnitPrice is reset to 0 by Quote_Line_Item_Before_Save on create, as for any new line)
        List<String> lineFields = createableFields(QuoteLineItem.SObjectType, LINE_SKIP, false);
        List<QuoteLineItem> srcLines = Database.query(
            'SELECT Id, ' + String.join(lineFields, ',') +
            ' FROM QuoteLineItem WHERE QuoteId = :quoteId ORDER BY SortOrder, CreatedDate');
        List<QuoteLineItem> newLines = new List<QuoteLineItem>();
        for (QuoteLineItem l : srcLines) {
            QuoteLineItem n = new QuoteLineItem(QuoteId = copy.Id);
            for (String f : lineFields) {
                n.put(f, l.get(f));
            }
            newLines.add(n);
        }
        insert newLines;
        Map<Id, Id> lineMap = new Map<Id, Id>();
        for (Integer i = 0; i < srcLines.size(); i++) {
            lineMap.put(srcLines[i].Id, newLines[i].Id);
        }

        // Configure Quote pricing records (decoration record + MOQ 1-4)
        List<String> pricingFields = createableFields(Quote_Line_Pricing__c.SObjectType, PRICING_SKIP, false);
        List<Quote_Line_Pricing__c> newPricing = new List<Quote_Line_Pricing__c>();
        for (Quote_Line_Pricing__c p : Database.query(
                'SELECT Quote_Line_Item__c, ' + String.join(pricingFields, ',') +
                ' FROM Quote_Line_Pricing__c WHERE Quote__c = :quoteId')) {
            if (p.Quote_Line_Item__c == null || !lineMap.containsKey(p.Quote_Line_Item__c)) {
                continue; // orphan record of a deleted line
            }
            Quote_Line_Pricing__c n = new Quote_Line_Pricing__c(
                Quote__c = copy.Id, Quote_Line_Item__c = lineMap.get(p.Quote_Line_Item__c));
            for (String f : pricingFields) {
                n.put(f, p.get(f));
            }
            newPricing.add(n);
        }
        insert newPricing;
        return copy.Id;
    }

    /** Sets the new revision as the Opportunity's synced quote (cannot run in the transaction that inserted its lines). */
    public class SyncJob implements Queueable {
        private final Id opportunityId;
        private final Id quoteId;
        public SyncJob(Id opportunityId, Id quoteId) {
            this.opportunityId = opportunityId;
            this.quoteId = quoteId;
        }
        public void execute(QueueableContext ctx) {
            update new Opportunity(Id = opportunityId, SyncedQuoteId = quoteId);
        }
    }

    // ------------------------------------------------------------------ helpers

    private static Quote loadQuote(Id quoteId) {
        List<Quote> rows = [
            SELECT Id, Name, Status, IsSyncing, OpportunityId, Revision_Number__c
            FROM Quote WHERE Id = :quoteId LIMIT 1
        ];
        if (rows.isEmpty()) {
            throw new AuraHandledException('Quote not found.');
        }
        return rows[0];
    }

    /** Null when a revision is allowed, otherwise the reason shown to the user. */
    @TestVisible
    private static String ineligibleReason(Quote q) {
        if (q.Status != STATUS_PRESENTED) {
            return 'A revision can only be created from a quote that is "' + STATUS_PRESENTED +
                   '" (this quote is "' + q.Status + '"). For follow-ups without a change, keep this quote.';
        }
        if (!q.IsSyncing) {
            return 'Only the synced (current) quote of the Opportunity can be revised. Open the synced quote, or use Start Sync first.';
        }
        Integer inactive = [
            SELECT COUNT() FROM QuoteLineItem WHERE QuoteId = :q.Id AND Product2.IsActive = false
        ];
        if (inactive > 0) {
            return inactive + ' line(s) use an inactive product. Replace them first - the new revision could not be submitted for approval.';
        }
        return null;
    }

    private static Integer currentRevision(Quote q) {
        return q.Revision_Number__c == null ? 1 : q.Revision_Number__c.intValue();
    }

    /** <Opportunity>_Ver1 -> <Opportunity>_Ver2; other names get _Ver<n> appended. */
    @TestVisible
    private static String nextName(Quote q) {
        Integer next = currentRevision(q) + 1;
        String base = q.Name == null ? 'Quote' : q.Name.replaceAll('_Ver\\d+$', '');
        String name = base + '_Ver' + next;
        return name.length() > 255 ? name.substring(0, 255) : name;
    }

    /** Createable custom and standard fields of an object, minus the skipped ones (lower-case names). */
    private static List<String> createableFields(Schema.SObjectType t, Set<String> skip, Boolean includeId) {
        List<String> out = new List<String>();
        if (includeId) {
            out.add('Id');
        }
        for (Schema.SObjectField sf : t.getDescribe().fields.getMap().values()) {
            Schema.DescribeFieldResult d = sf.getDescribe();
            String n = d.getName();
            if (!d.isCreateable() || skip.contains(n.toLowerCase()) || d.getType() == Schema.DisplayType.ADDRESS) {
                continue;
            }
            out.add(n);
        }
        return out;
    }

    private static String messageOf(Exception e) {
        if (e instanceof DmlException) {
            return ((DmlException) e).getDmlMessage(0);
        }
        return e.getMessage();
    }
}