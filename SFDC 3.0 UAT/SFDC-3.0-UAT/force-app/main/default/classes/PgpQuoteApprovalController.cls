/**
 * Pending Quote approvals for the current user (MOM: pending approvals + bulk approval).
 *
 * Lightning has no reliable mass approve for approval requests, so the pgpPendingApprovals
 * component lists the user's pending Quote work items and approves / rejects the selected
 * ones in one go. Only work items assigned to the user (directly or through a queue the
 * user belongs to) can be decided here.
 */
public with sharing class PgpQuoteApprovalController {

    public class PendingQuote {
        @AuraEnabled public Id workItemId { get; set; }
        @AuraEnabled public Id quoteId { get; set; }
        @AuraEnabled public String quoteName { get; set; }
        @AuraEnabled public String quoteNumber { get; set; }
        @AuraEnabled public String accountName { get; set; }
        @AuraEnabled public String opportunityName { get; set; }
        @AuraEnabled public String lob { get; set; }
        @AuraEnabled public String pricingMethod { get; set; }
        @AuraEnabled public Decimal grandTotal { get; set; }
        @AuraEnabled public String currencyCode { get; set; }
        @AuraEnabled public String submittedBy { get; set; }
        @AuraEnabled public Datetime submittedOn { get; set; }
        // 22-Oct-2026 card redesign
        @AuraEnabled public Integer revision { get; set; }
        @AuraEnabled public String customerRequest { get; set; }
        /** Total after taxes as in the PDF / approval email (e.g. 'Rs. 5,81,976.00'). */
        @AuraEnabled public String totalText { get; set; }
    }

    public class DecisionResult {
        @AuraEnabled public Integer succeeded { get; set; }
        @AuraEnabled public List<String> errors { get; set; }
    }

    /** Pending Quote approval requests assigned to the current user or one of the user's queues. */
    @AuraEnabled(cacheable=true)
    public static List<PendingQuote> getMyPendingQuotes() {
        try {
            List<ProcessInstanceWorkitem> items = myWorkItems(null);
            Set<Id> quoteIds = new Set<Id>();
            for (ProcessInstanceWorkitem w : items) {
                quoteIds.add(w.ProcessInstance.TargetObjectId);
            }
            Map<Id, Quote> quotes = new Map<Id, Quote>([
                SELECT Id, Name, QuoteNumber, Account.Name, Opportunity.Name, LoB__c,
                       Pricing_Method__c, GrandTotal, CurrencyIsoCode, Revision_Number__c, Description
                FROM Quote WHERE Id IN :quoteIds
            ]);
            List<PendingQuote> rows = toRows(items, quotes);
            // real totals (same calculation as the Price Quotation) for the first quotes - each costs a few queries
            Integer budget = 15;
            for (PendingQuote r : rows) {
                if (budget-- <= 0) {
                    break;
                }
                try {
                    r.totalText = PgpPriceQuotationController.getQuotation(r.quoteId, 18).grandTotal;
                } catch (Exception e) {
                    r.totalText = null;
                }
            }
            return rows;
        } catch (Exception e) {
            throw new AuraHandledException('Unable to load pending approvals: ' + e.getMessage());
        }
    }

    /** One row per work item whose quote the user can see. */
    @TestVisible
    private static List<PendingQuote> toRows(List<ProcessInstanceWorkitem> items, Map<Id, Quote> quotes) {
        List<PendingQuote> out = new List<PendingQuote>();
        for (ProcessInstanceWorkitem w : items) {
            Quote q = quotes.get(w.ProcessInstance.TargetObjectId);
            if (q == null) {
                continue; // quote not visible to the user
            }
            PendingQuote p = new PendingQuote();
            p.workItemId      = w.Id;
            p.quoteId         = q.Id;
            p.quoteName       = q.Name;
            p.quoteNumber     = q.QuoteNumber;
            p.accountName     = q.Account?.Name;
            p.opportunityName = q.Opportunity?.Name;
            p.lob             = q.LoB__c;
            p.pricingMethod   = q.Pricing_Method__c;
            p.grandTotal      = q.GrandTotal;
            p.currencyCode    = (String) q.get('CurrencyIsoCode');
            p.submittedBy     = w.ProcessInstance.SubmittedBy?.Name;
            p.submittedOn     = w.CreatedDate;
            p.revision        = q.Revision_Number__c == null ? 1 : q.Revision_Number__c.intValue();
            p.customerRequest = p.revision > 1 ? q.Description : null;
            out.add(p);
        }
        return out;
    }

    /**
     * Approves or rejects the selected work items with one comment.
     *
     * @param workItemIds ProcessInstanceWorkitem ids from getMyPendingQuotes
     * @param action      'Approve' or 'Reject'
     * @param comments    approval comment (required when rejecting)
     */
    @AuraEnabled
    public static DecisionResult decide(List<Id> workItemIds, String action, String comments) {
        if (workItemIds == null || workItemIds.isEmpty()) {
            throw new AuraHandledException('Select at least one quote.');
        }
        if (action != 'Approve' && action != 'Reject') {
            throw new AuraHandledException('Unknown action: ' + action);
        }
        if (action == 'Reject' && String.isBlank(comments)) {
            throw new AuraHandledException('Enter a comment to reject - it is kept as the rejection remark.');
        }

        // Only items that are really assigned to this user can be decided.
        Set<Id> allowed = new Map<Id, ProcessInstanceWorkitem>(myWorkItems(new Set<Id>(workItemIds))).keySet();
        DecisionResult result = new DecisionResult();
        result.succeeded = 0;
        result.errors = new List<String>();
        List<Approval.ProcessWorkitemRequest> requests = buildRequests(workItemIds, allowed, action, comments, result.errors);

        if (!requests.isEmpty()) {
            List<Approval.ProcessResult> results = Approval.process(requests, false);
            for (Integer i = 0; i < results.size(); i++) {
                if (results[i].isSuccess()) {
                    result.succeeded++;
                } else {
                    for (Database.Error err : results[i].getErrors()) {
                        result.errors.add(requests[i].getWorkitemId() + ': ' + err.getMessage());
                    }
                }
            }
        }
        return result;
    }

    /** Approval requests for the allowed ids; ids not assigned to the user are reported in errors. */
    @TestVisible
    private static List<Approval.ProcessWorkitemRequest> buildRequests(
        List<Id> workItemIds, Set<Id> allowed, String action, String comments, List<String> errors
    ) {
        List<Approval.ProcessWorkitemRequest> requests = new List<Approval.ProcessWorkitemRequest>();
        for (Id wid : workItemIds) {
            if (!allowed.contains(wid)) {
                errors.add(wid + ': not assigned to you or already decided.');
                continue;
            }
            Approval.ProcessWorkitemRequest req = new Approval.ProcessWorkitemRequest();
            req.setWorkitemId(wid);
            req.setAction(action);
            req.setComments(comments);
            requests.add(req);
        }
        return requests;
    }

    /** Pending Quote work items for the user and the user's queues; optionally limited to some ids. */
    private static List<ProcessInstanceWorkitem> myWorkItems(Set<Id> onlyIds) {
        Set<Id> actors = new Set<Id>{ UserInfo.getUserId() };
        for (GroupMember gm : [
            SELECT GroupId FROM GroupMember
            WHERE UserOrGroupId = :UserInfo.getUserId() AND Group.Type = 'Queue'
        ]) {
            actors.add(gm.GroupId);
        }
        String soql =
            'SELECT Id, CreatedDate, ProcessInstance.TargetObjectId, ProcessInstance.SubmittedBy.Name ' +
            'FROM ProcessInstanceWorkitem ' +
            'WHERE ActorId IN :actors AND ProcessInstance.Status = \'Pending\' ' +
            'AND ProcessInstance.TargetObject.Type = \'Quote\'' +
            (onlyIds == null ? '' : ' AND Id IN :onlyIds') +
            ' ORDER BY CreatedDate LIMIT 500';
        return Database.query(soql);
    }
}