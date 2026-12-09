/**
 * [NEW - Configure Quote] Notifies everyone involved in a quote's approval (the LOB approvers and the
 * submitter / sales rep - never the customer) when the approval finishes (02-Nov-2026). Invoked from
 * Quote_After_Save on the Costing Pricing Approved and Costing Pricing Rejected status changes.
 * On approval: a clean "approved" notice. On rejection: the same audience, with the rejection
 * reason / comments captured from the approval step.
 */
public without sharing class QuoteApprovalNotifier {

    public class Request {
        @InvocableVariable(required=true) public Id quoteId;
    }

    @InvocableMethod(label='Notify Quote Approval Decision' description='Emails the approvers and submitter when a quote is approved or rejected (not the customer).')
    public static void notify(List<Request> requests) {
        Set<Id> quoteIds = new Set<Id>();
        for (Request r : requests) {
            if (r != null && r.quoteId != null) { quoteIds.add(r.quoteId); }
        }
        if (quoteIds.isEmpty()) {
            return;
        }

        Map<Id, Quote> quotes = new Map<Id, Quote>([
            SELECT Id, Status, Owner.Email,
                   LOB_Approver_1__r.Email, LOB_Approver_2__r.Email, LOB_Approver_3__r.Email
            FROM Quote WHERE Id IN :quoteIds
        ]);

        // The full quotation layout + APPROVED / REJECTED banner + PDF comes from these templates.
        Map<String, Id> tmpl = new Map<String, Id>();
        for (EmailTemplate t : [SELECT Id, DeveloperName FROM EmailTemplate
                WHERE DeveloperName IN ('Quote_Decision_Approved', 'Quote_Decision_Rejected')]) {
            tmpl.put(t.DeveloperName, t.Id);
        }

        List<Messaging.SingleEmailMessage> emails = new List<Messaging.SingleEmailMessage>();
        for (Quote q : quotes.values()) {
            List<String> to = recipients(q);
            Boolean approved = q.Status == 'Costing Pricing Approved';
            Id templateId = tmpl.get(approved ? 'Quote_Decision_Approved' : 'Quote_Decision_Rejected');
            if (to.isEmpty() || templateId == null) {
                continue;
            }
            Messaging.SingleEmailMessage m = new Messaging.SingleEmailMessage();
            m.setTemplateId(templateId);              // full layout + banner + attached PDF
            m.setWhatId(q.Id);                         // {!relatedTo} in the template
            m.setTargetObjectId(UserInfo.getUserId()); // merge context only, not a recipient
            m.setTreatTargetObjectAsRecipient(false);
            m.setSaveAsActivity(false);
            m.setToAddresses(to);
            emails.add(m);
        }
        if (!emails.isEmpty()) {
            Messaging.sendEmail(emails, false);
        }

        stampApprovalTrail(quoteIds);
    }

    /**
     * Stamps the full approver trail (every step: approver, decision, date, comment) onto
     * Quote.Approval_Trail__c from the Approval History. Only the trail changes (not Status), so this
     * does not re-trigger the decision notification. The guard prevents a double run in one transaction.
     */
    @TestVisible private static Boolean trailStamped = false;
    private static void stampApprovalTrail(Set<Id> quoteIds) {
        if (trailStamped) {
            return;
        }
        trailStamped = true;

        // Latest approval process instance per quote
        Map<Id, Id> latestInstanceByQuote = new Map<Id, Id>();
        for (ProcessInstance pi : [
            SELECT Id, TargetObjectId FROM ProcessInstance
            WHERE TargetObjectId IN :quoteIds ORDER BY CreatedDate ASC
        ]) {
            latestInstanceByQuote.put(pi.TargetObjectId, pi.Id); // last wins = latest
        }
        if (latestInstanceByQuote.isEmpty()) {
            return;
        }

        Map<Id, List<String>> linesByQuote = new Map<Id, List<String>>();
        for (ProcessInstanceStep s : [
            SELECT ProcessInstance.TargetObjectId, StepStatus, Actor.Name, Comments, CreatedDate
            FROM ProcessInstanceStep
            WHERE ProcessInstanceId IN :latestInstanceByQuote.values()
              AND StepStatus IN ('Approved', 'Rejected')
            ORDER BY CreatedDate ASC
        ]) {
            Id qId = s.ProcessInstance.TargetObjectId;
            if (!linesByQuote.containsKey(qId)) { linesByQuote.put(qId, new List<String>()); }
            Integer n = linesByQuote.get(qId).size() + 1;
            String at = s.CreatedDate == null ? '' : s.CreatedDate.format('dd-MMM-yyyy HH:mm');
            // Email approvals run as the email-service user, so Actor.Name is that user, not the real
            // approver. The real approver is captured in the comment as "via Email from <Name>" by
            // QuoteApprovalEmailHandler - use it for the trail so the audit shows who actually decided.
            String actorName = (s.Actor == null ? 'Unknown' : s.Actor.Name);
            String comment = s.Comments;
            String channel = '';
            if (String.isNotBlank(comment)) {
                Matcher em = Pattern.compile('(?i)\\s*via Email from (.+?)\\s*$').matcher(comment);
                if (em.find()) {
                    actorName = em.group(1).trim();
                    comment = em.replaceAll('').trim();
                    channel = ' via Email';
                }
            }
            String line = 'Approver ' + n + ' - ' + actorName
                + ': ' + s.StepStatus + ' on ' + at + channel
                + (String.isBlank(comment) ? '' : ' - "' + comment + '"');
            linesByQuote.get(qId).add(line);
        }

        List<Quote> toUpdate = new List<Quote>();
        for (Id qId : linesByQuote.keySet()) {
            // Only the audit trail is stamped here. Actual_Approver__c is set separately by
            // QuoteApprovalEmailHandler (real sender for email approvals), so it is not written here.
            toUpdate.add(new Quote(
                Id = qId,
                Approval_Trail__c = String.join(linesByQuote.get(qId), '\n')
            ));
        }
        if (!toUpdate.isEmpty()) {
            update toUpdate;
        }
    }

    /** Approvers (distinct, non-blank) + the submitter / sales rep (quote owner). Never the customer. */
    private static List<String> recipients(Quote q) {
        Set<String> addrs = new Set<String>();
        if (q.Owner != null && String.isNotBlank(q.Owner.Email)) { addrs.add(q.Owner.Email); }
        if (q.LOB_Approver_1__r != null && String.isNotBlank(q.LOB_Approver_1__r.Email)) { addrs.add(q.LOB_Approver_1__r.Email); }
        if (q.LOB_Approver_2__r != null && String.isNotBlank(q.LOB_Approver_2__r.Email)) { addrs.add(q.LOB_Approver_2__r.Email); }
        if (q.LOB_Approver_3__r != null && String.isNotBlank(q.LOB_Approver_3__r.Email)) { addrs.add(q.LOB_Approver_3__r.Email); }
        return new List<String>(addrs);
    }

    @TestVisible
    private static String reasonFor(Quote q, Map<Id, String> comments) {
        if (comments.containsKey(q.Id)) { return comments.get(q.Id); }
        return String.isNotBlank(q.Quote_Rejected_Reason__c) ? q.Quote_Rejected_Reason__c : 'No reason was provided.';
    }
}