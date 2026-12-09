/**
 * Email Service "QuoteApprovalReply" (19-Oct-2026): the Approve / Reject buttons in the quote
 * approval email are mailto links to this service. The email subject carries the action and a
 * reference "[QA-<QuoteId>]"; the body may hold the approver's comment.
 *
 * The sender must be the approver of the pending request (matched by the user's email address;
 * queue members and delegated approvers count). The service runs as its "run as" user, so the
 * approval history shows that user as actor with "(by email from <approver>)" in the comment,
 * and the real approver is recorded in the Approval History / Approval Trail.
 */
public without sharing class QuoteApprovalEmailHandler implements Messaging.InboundEmailHandler {

    private static final Pattern REF = Pattern.compile('\\[QA-([a-zA-Z0-9]{15,18})\\]');
    private static final Pattern BODY_REF = Pattern.compile('Quote ID:\\s*([a-zA-Z0-9]{15,18})');

    public Messaging.InboundEmailResult handleInboundEmail(Messaging.InboundEmail email, Messaging.InboundEnvelope envelope) {
        Messaging.InboundEmailResult result = new Messaging.InboundEmailResult();
        result.success = true;
        String sender = email.fromAddress == null ? '' : email.fromAddress.trim().toLowerCase();
        try {
            Id quoteId = parseQuoteId(email.subject, email.plainTextBody);
            String action = parseAction(email.subject, email.plainTextBody);
            if (quoteId == null || action == null) {
                return fail(result, 'The email was not recognised. Use the Approve or Reject button in the approval email and do not change the subject.');
            }
            List<User> senders = [SELECT Id, Name FROM User WHERE Email = :sender AND IsActive = true];
            if (senders.isEmpty()) {
                return fail(result, 'No active Salesforce user has the email address ' + sender + '.');
            }
            ProcessInstanceWorkitem item = testWorkitem != null ? testWorkitem : findWorkitem(quoteId, senders);
            Quote q = [SELECT Id, Name, QuoteNumber FROM Quote WHERE Id = :quoteId];
            if (item == null) {
                return fail(result, 'Quote ' + q.QuoteNumber + ' has no pending approval request for you (already decided, recalled, or assigned to someone else).');
            }
            User approver = senderFor(item, senders);
            String comments = parseComments(email.plainTextBody);
            Approval.ProcessWorkitemRequest req = new Approval.ProcessWorkitemRequest();
            req.setWorkitemId(item.Id);
            req.setAction(action);
            req.setComments((String.isBlank(comments) ? '' : comments + ' ') + 'via Email from ' + approver.Name);
            Approval.ProcessResult pr = Approval.process(req);
            if (!pr.isSuccess()) {
                return fail(result, 'Salesforce could not ' + action.toLowerCase() + ' quote ' + q.QuoteNumber + ': ' + pr.getErrors()[0].getMessage());
            }
            // The standard "Actual Approver" shows the email-service run-as user; record the REAL approver here.
            try {
                update new Quote(Id = q.Id, Actual_Approver__c = approver.Id);
            } catch (Exception e) {
                System.debug(LoggingLevel.WARN, 'Actual_Approver not set: ' + e.getMessage());
            }
            recordDecision(q, action, approver, comments);
        } catch (Exception e) {
            return fail(result, 'The approval email could not be processed: ' + e.getMessage());
        }
        return result;
    }

    /** Tests only: a work item to use instead of a real pending approval (the org's data rules block one in tests). */
    @TestVisible
    private static ProcessInstanceWorkitem testWorkitem;

    /** Confirms the emailed decision. The real approver is recorded in the Approval History and the
        Approval Trail (the Approved By / Rejected By fields were removed on 02-Nov-2026). */
    @TestVisible
    private static void recordDecision(Quote q, String action, User approver, String comments) {
        confirm(approver.Id, q, action, comments);
    }

    /** "[QA-<QuoteId>]" from the subject (or body). */
    @TestVisible
    private static Id parseQuoteId(String subject, String body) {
        for (String s : new List<String>{ subject, body }) {
            if (s == null) {
                continue;
            }
            // "[QA-<id>]" in the subject, or "Quote ID: <id>" in the reference block of the body
            Matcher m = REF.matcher(s);
            if (!m.find()) {
                m = BODY_REF.matcher(s);
                if (!m.find()) {
                    continue;
                }
            }
            try {
                Id candidate = Id.valueOf(m.group(1));
                return candidate.getSObjectType() == Quote.SObjectType ? candidate : null;
            } catch (Exception e) {
                return null;
            }
        }
        return null;
    }

    /** 'Approve' / 'Reject' from the subject's first word, else the body's first line. */
    @TestVisible
    private static String parseAction(String subject, String body) {
        String s = subject == null ? '' : subject.toUpperCase().replaceAll('^\\s*((RE|FW|FWD|AW|WG)\\s*:\\s*)*', '');
        if (s.startsWith('APPROVE')) {
            return 'Approve';
        }
        if (s.startsWith('REJECT')) {
            return 'Reject';
        }
        String first = body == null ? '' : body.trim().split('\n')[0].trim().toUpperCase();
        if (first.startsWith('APPROVE') || first == 'YES') {
            return 'Approve';
        }
        if (first.startsWith('REJECT') || first == 'NO') {
            return 'Reject';
        }
        return null;
    }

    /** Text after the APPROVED / REJECTED line, without the 'Comments:' prompt and any quoted reply. */
    @TestVisible
    private static String parseComments(String body) {
        if (String.isBlank(body)) {
            return '';
        }
        List<String> keep = new List<String>();
        List<String> lines = body.replace('\r', '').split('\n');
        for (Integer i = 0; i < lines.size(); i++) {
            String l = lines[i].trim();
            if (i == 0 && (l.toUpperCase().startsWith('APPROVE') || l.toUpperCase().startsWith('REJECT'))) {
                continue;
            }
            if (l.startsWith('IMPORTANT:') || l.startsWith('For system use only') || l.startsWith('>') || l.startsWith('-----Original') || (l.startsWith('On ') && l.endsWith('wrote:')) || l.startsWith('From:')) {
                break;
            }
            l = l.replaceFirst('(?i)^comments?\\s*:\\s*', '');
            if (String.isNotBlank(l)) {
                keep.add(l);
            }
        }
        String c = String.join(keep, ' ').trim();
        return c.length() > 3900 ? c.substring(0, 3900) : c;
    }

    /** Pending work item of the quote that one of the sender users may decide (actor, queue member or delegate). */
    private static ProcessInstanceWorkitem findWorkitem(Id quoteId, List<User> senders) {
        Set<Id> me = new Map<Id, User>(senders).keySet();
        List<ProcessInstanceWorkitem> items = [
            SELECT Id, ActorId FROM ProcessInstanceWorkitem
            WHERE ProcessInstance.TargetObjectId = :quoteId AND ProcessInstance.Status = 'Pending'
        ];
        if (items.isEmpty()) {
            return null;
        }
        Set<Id> queues = new Set<Id>();
        for (GroupMember gm : [SELECT GroupId FROM GroupMember WHERE UserOrGroupId IN :me]) {
            queues.add(gm.GroupId);
        }
        Set<Id> actors = new Set<Id>();
        for (ProcessInstanceWorkitem w : items) {
            actors.add(w.ActorId);
        }
        Map<Id, User> delegates = new Map<Id, User>([SELECT Id, DelegatedApproverId FROM User WHERE Id IN :actors]);
        for (ProcessInstanceWorkitem w : items) {
            User actor = delegates.get(w.ActorId);
            if (me.contains(w.ActorId) || queues.contains(w.ActorId) ||
                (actor != null && me.contains(actor.DelegatedApproverId))) {
                return w;
            }
        }
        return null;
    }

    private static User senderFor(ProcessInstanceWorkitem item, List<User> senders) {
        for (User u : senders) {
            if (u.Id == item.ActorId) {
                return u;
            }
        }
        return senders[0];
    }

    private static void confirm(Id userId, Quote q, String action, String comments) {
        try {
            Messaging.SingleEmailMessage m = new Messaging.SingleEmailMessage();
            m.setTargetObjectId(userId);
            m.setSaveAsActivity(false);
            m.setSubject('Quote ' + q.QuoteNumber + ' ' + (action == 'Approve' ? 'approved' : 'rejected') + ' - ' + q.Name);
            m.setPlainTextBody('Your decision was recorded: quote ' + q.QuoteNumber + ' (' + q.Name + ') was ' +
                (action == 'Approve' ? 'approved' : 'rejected') + '.' +
                (String.isBlank(comments) ? '' : '\nComment: ' + comments));
            Messaging.sendEmail(new List<Messaging.Email>{ m }, false);
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'Confirmation email not sent: ' + e.getMessage());
        }
    }

    private static Messaging.InboundEmailResult fail(Messaging.InboundEmailResult r, String message) {
        r.success = false;
        r.message = message;
        return r;
    }
}