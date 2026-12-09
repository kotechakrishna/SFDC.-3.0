/**
 * Account UFRS-22: when a US / Canada Sold-To Branch account finishes its FIRST Multi-Level approval
 * (Approval_Status__c -> Approved, no SAP customer number yet), emails the Sales Recommendation to the
 * US finance queue (User Matrix: Object = Account, Process = 'Sales Recommendation - Finance'), CC the
 * account owner and the CSR, with the account's customer files attached.
 *
 * Called by an after-save flow. The invocable only enqueues this Queueable, so the approval steps and
 * comments (including the final approver's) are committed and visible when the email is rendered.
 * If no job can be enqueued (limit reached / context does not allow it) the same work runs inline; the
 * approval may then not be committed yet and the "exactly one Approved ProcessInstance" check skips (logged).
 * The template only renders data while renderAllowed is set (just around sendEmail). A message that fails with attachments
 * is retried once without them, with a note in the body.
 * Work is done in chunks of CHUNK_SIZE accounts per execution (the Visualforce template runs its own
 * queries for every message, so a big batch would exceed the SOQL limit); the rest is chained.
 *
 * Manual path (UFRS Account-29): sendManual(accountId), called by SendToFinanceAction from a user button, sends the same
 * email synchronously for one account and returns the outcome. Its gate differs from the automatic one: at least one
 * Approved approval (resend allowed), any AccountNumber, and the running user needs edit access to the account.
 *
 * Never throws: failures go to Error_Log__c. Queries run WITH SYSTEM_MODE (same result for every
 * user, including the last approver who runs the job); values are used only as email addresses and
 * file ids, never returned to a user. The files list in the email body is built by the template
 * controller (SalesRecommendationNoticeController) from selectAttachments, so body and attachments match.
 */
public with sharing class SalesRecommendationNotifier implements Queueable {

    public static final String TEMPLATE = 'Sales_Recommendation_Finance';
    private static final String CLASS_NAME = 'SalesRecommendationNotifier';
    private static final String MATRIX_OBJECT = 'Account';
    private static final String MATRIX_PROCESS = 'Sales Recommendation - Finance';
    private static final String RECORD_TYPE_BRANCH = 'Branch';
    /** Account.Partner_Function_Grouping__c API value "Branch - Sold To/Bill To/Ship To". */
    private static final String SOLD_TO = 'BP01';
    private static final Set<String> COUNTRIES = new Set<String>{ 'US', 'CA' };
    /** Document types (ContentVersion__c) sent to Finance; any other type / untyped file is neither attached nor listed. */
    private static final Set<String> ATTACH_TYPES = new Set<String>{
        'W-9', 'ST-3', 'Credit Application', 'Resale Certificate', 'Sales & Use Tax', 'Legal Document'
    };
    /** Raw bytes of attachments per email (Salesforce limit for one email is 10 MB). */
    @TestVisible
    private static Integer MAX_BYTES = 10 * 1024 * 1024;
    @TestVisible
    private static Integer MAX_FILES = 20;
    @TestVisible
    private static Integer CHUNK_SIZE = 5;

    /** Tests only: replaces CSR_Contact__mdt.getAll() (CMDT rows cannot be inserted in tests). */
    @TestVisible
    private static Map<String, CSR_Contact__mdt> csrOverride;
    /** Tests only: country code -> finance queue To addresses (skips the User Matrix / Group lookup). */
    @TestVisible
    private static Map<String, List<String>> queueEmailOverride;
    /** Tests only: Approved ProcessInstance count per account (ProcessInstance cannot be inserted in a test). */
    @TestVisible
    private static Map<Id, Integer> approvedCountOverride;

    /** Files chosen for the email: what is attached and what was left out (by name). */
    public class Selection {
        public List<Id> versionIds = new List<Id>();
        public List<String> attachedNames = new List<String>();
        public List<String> skippedNames = new List<String>();
        /** Every matching file (attached or not) with its document type, newest first (for the Send To Finance preview). */
        public List<TypedFile> allFiles = new List<TypedFile>();
    }

    /** One customer file of a Finance document type; willAttach = false when over the size / count caps. */
    public class TypedFile {
        public String docType;
        public Id contentDocumentId;
        public String title;
        public String fileExtension;
        public Integer sizeBytes;
        public Boolean willAttach;
    }

    /** Result of the manual gate: message (null = passed), plus the loaded account and recipients when passed. */
    private class Gate {
        String message;
        Account acct;
        List<String> to;
        /** Name of the Finance queue when its own email address is the recipient; null when the To list is member emails. */
        String queueName;
    }

    /** Gate outcome for the Send To Finance preview: message (null = can send) and the To / CC lines as shown to a person. */
    public class PreviewGate {
        public String message;
        public String toRecipients;
        public String ccRecipients;
    }

    /** Outcome of the manual send, shown to the user. */
    public class ManualResult {
        public Boolean success;
        public String message;
        ManualResult(Boolean success, String message) {
            this.success = success;
            this.message = message;
        }
    }

    private List<Id> accountIds;

    private SalesRecommendationNotifier(List<Id> accountIds) {
        this.accountIds = accountIds;
    }

    // ------------------------------------------------------------------ entry point (flow)

    @InvocableMethod(label='Send Sales Recommendation to Finance' description='Emails the Sales Recommendation of a US/Canada Sold-To Branch account to the finance queue after its first approval (CC owner and CSR, customer files attached).' category='Email')
    public static void notify(List<Id> accountIds) {
        try {
            if (accountIds == null || accountIds.isEmpty()) {
                return;
            }
            Set<Id> unique = new Set<Id>();
            List<Id> ids = new List<Id>();
            for (Id i : accountIds) {
                if (i != null && unique.add(i)) {
                    ids.add(i);
                }
            }
            if (ids.isEmpty()) {
                return;
            }
            SalesRecommendationNotifier job = new SalesRecommendationNotifier(ids);
            if (Limits.getQueueableJobs() < Limits.getLimitQueueableJobs()) {
                try {
                    System.enqueueJob(job);
                    return;
                } catch (Exception e) {
                    // not allowed in this context: fall through and run inline
                }
            }
            job.execute(null);
        } catch (Exception e) {
            flush(new List<Error_Log__c>{ log(null, e.getMessage()) });
        }
    }

    // ------------------------------------------------------------------ queueable

    public void execute(QueueableContext context) {
        List<Error_Log__c> logs = new List<Error_Log__c>();
        try {
            // tests cannot chain jobs: process everything in one pass there
            Integer size = Test.isRunningTest() ? accountIds.size() : CHUNK_SIZE;
            List<Id> chunk = new List<Id>();
            List<Id> rest = new List<Id>();
            for (Integer i = 0; i < accountIds.size(); i++) {
                if (i < size) {
                    chunk.add(accountIds[i]);
                } else {
                    rest.add(accountIds[i]);
                }
            }
            try {
                send(chunk, logs);
            } catch (Exception e) {
                logs.add(log(null, e.getMessage()));
            }
            if (!rest.isEmpty()) {
                try {
                    if (Limits.getQueueableJobs() >= Limits.getLimitQueueableJobs()) {
                        throw new EmailServiceController.EmailServiceException('Queueable limit reached');
                    }
                    System.enqueueJob(new SalesRecommendationNotifier(rest));
                } catch (Exception e) {
                    logs.add(log(null, 'Sales Recommendation not sent for ' + rest.size()
                        + ' account(s) (could not chain): ' + e.getMessage()));
                }
            }
        } catch (Exception e) {
            logs.add(log(null, e.getMessage()));
        }
        flush(logs);
    }

    private static void send(List<Id> ids, List<Error_Log__c> logs) {
        List<Account> accounts = [
            SELECT Id, AccountNumber, CSR__c, Country__c, Partner_Function_Grouping__c,
                   RecordType.DeveloperName, Owner.Email, Owner.IsActive
            FROM Account
            WHERE Id IN :ids
            WITH SYSTEM_MODE
        ];
        // 1. gate (the flow filters too, but flows can be bypassed)
        List<Account> eligible = new List<Account>();
        Set<Id> eligibleIds = new Set<Id>();
        Set<String> codes = new Set<String>();
        for (Account a : accounts) {
            if (isEligible(a)) {
                eligible.add(a);
                eligibleIds.add(a.Id);
                codes.add(QuoteApproverService.countryCode(a.Country__c));
            }
        }
        if (eligible.isEmpty()) {
            return;
        }
        // 2. real, first approval only: exactly one Approved ProcessInstance (0 = status set without an
        //    approval or not committed yet, more than 1 = resubmit)
        Map<Id, Integer> approved = approvedCounts(eligibleIds);
        // 3. recipients
        Map<String, List<String>> queueTo = queueRecipients(codes, logs);
        Map<String, String> csrEmail = csrEmails();
        Map<Id, Selection> files = selectAll(eligibleIds);

        List<Pending> pending = new List<Pending>();
        for (Account a : eligible) {
            Integer approvedCount = approved.containsKey(a.Id) ? approved.get(a.Id) : 0;
            if (approvedCount != 1) {
                if (approvedCount == 0) {
                    logs.add(log(a.Id, 'Sales Recommendation not sent: no Approved approval request found for the account.'));
                }
                continue;
            }
            List<String> to = queueTo.get(QuoteApproverService.countryCode(a.Country__c));
            if (to == null || to.isEmpty()) {
                logs.add(log(a.Id, noRecipientMessage(a)));
                continue;
            }
            pending.add(buildPending(a, to, csrEmail, files.get(a.Id)));
        }
        if (pending.isEmpty()) {
            return;
        }
        dispatch(pending, logs, new Set<Id>(), new Set<Id>());
    }

    private static String noRecipientMessage(Account a) {
        return 'No finance queue email or active member found in User Matrix ('
            + MATRIX_PROCESS + ') for country ' + a.Country__c;
    }

    /** Active CSR name (lower case) -> email. */
    private static Map<String, String> csrEmails() {
        Map<String, String> csrEmail = new Map<String, String>();
        for (CSR_Contact__mdt c : (csrOverride != null ? csrOverride : CSR_Contact__mdt.getAll()).values()) {
            if (c.Active__c && String.isNotBlank(c.Email__c) && String.isNotBlank(c.CSR_Name__c)) {
                csrEmail.put(c.CSR_Name__c.trim().toLowerCase(), c.Email__c);
            }
        }
        return csrEmail;
    }

    /** CC rule: owner (when active) and the CSR, never a duplicate of a To address; reply-to is the owner. */
    private static Pending buildPending(Account a, List<String> to, Map<String, String> csrEmail, Selection s) {
        Set<String> toLower = new Set<String>();
        for (String t : to) {
            toLower.add(t.toLowerCase());
        }
        Map<String, String> cc = new Map<String, String>();
        String ownerEmail = null;
        if (a.Owner != null && a.Owner.IsActive == true && String.isNotBlank(a.Owner.Email)) {
            ownerEmail = a.Owner.Email.trim();
            addCc(cc, toLower, ownerEmail);
        }
        if (String.isNotBlank(a.CSR__c)) {
            addCc(cc, toLower, csrEmail.get(a.CSR__c.trim().toLowerCase()));
        }
        Pending p = new Pending();
        p.accountId = a.Id;
        p.to = to;
        p.cc = cc.values();
        p.replyTo = ownerEmail;
        p.versionIds = s == null ? new List<Id>() : s.versionIds;
        return p;
    }

    /**
     * Sends the pendings: first with attachments, then once more without for those that failed with files.
     * failed receives the account ids that were not sent at all; noAttach those sent only after the retry.
     */
    private static void dispatch(List<Pending> pending, List<Error_Log__c> logs, Set<Id> failed, Set<Id> noAttach) {
        if (Limits.getEmailInvocations() >= Limits.getLimitEmailInvocations()) {
            logs.add(log(null, 'Email invocation limit reached; Sales Recommendation email not sent.'));
            for (Pending p : pending) {
                failed.add(p.accountId);
            }
            return;
        }
        // first pass: with attachments
        List<Pending> retry = deliver(pending, true, logs, failed);
        if (retry.isEmpty()) {
            return;
        }
        // retry once, without attachments, with a note in the body; one extra sendEmail call for all failed
        if (Limits.getEmailInvocations() >= Limits.getLimitEmailInvocations()) {
            logs.add(log(null, 'Email invocation limit reached; Sales Recommendation retry without attachments not sent.'));
            return;
        }
        for (Pending p : retry) {
            failed.remove(p.accountId);
            noAttach.add(p.accountId);
            SalesRecommendationNoticeController.attachmentsFailedIds.add(p.accountId);
        }
        try {
            deliver(retry, false, logs, failed);
        } finally {
            SalesRecommendationNoticeController.attachmentsFailedIds.clear();
        }
        noAttach.removeAll(failed);
    }

    // ------------------------------------------------------------------ manual send (button)

    /**
     * Manual send for one account, synchronous. Gate: US/Canada Sold-To Branch, at least one Approved approval,
     * running user has edit access. Returns a plain user message either way.
     */
    public static ManualResult sendManual(Id accountId) {
        List<Error_Log__c> logs = new List<Error_Log__c>();
        try {
            Gate g = evaluateGate(accountId, logs);
            if (g.message != null) {
                return new ManualResult(false, g.message);
            }
            Account a = g.acct;
            List<String> to = g.to;
            Selection s = selectAll(new Set<Id>{ accountId }).get(accountId);
            List<Pending> pending = new List<Pending>{ buildPending(a, to, csrEmails(), s) };
            Set<Id> failed = new Set<Id>();
            Set<Id> noAttach = new Set<Id>();
            dispatch(pending, logs, failed, noAttach);
            if (failed.contains(accountId)) {
                return new ManualResult(false, 'The email could not be sent to Finance. Please try again or contact your administrator.');
            }
            Integer n = s == null ? 0 : s.versionIds.size();
            Boolean withoutFiles = noAttach.contains(accountId);
            String msg;
            if (withoutFiles) {
                msg = 'Sent to Finance without the attachments (they could not be sent); the email notes this.';
            } else if (n == 0) {
                msg = 'Sent to Finance (no matching customer files found to attach).';
            } else {
                msg = 'Sent to Finance (' + n + (n == 1 ? ' file' : ' files') + ' attached).';
            }
            if (!withoutFiles && s != null && !s.skippedNames.isEmpty()) {
                msg += ' ' + s.skippedNames.size() + (s.skippedNames.size() == 1 ? ' file was' : ' files were')
                    + ' not attached because of the email size or file count limit.';
            }
            return new ManualResult(true, msg);
        } catch (Exception e) {
            logs.add(log(accountId, e.getMessage()));
            return new ManualResult(false, 'The email could not be sent to Finance. Please try again or contact your administrator.');
        } finally {
            flush(logs);
        }
    }

    /**
     * Check-only version of the manual gate (same checks and messages as sendManual, in the same order):
     * returns null when the account can be sent, otherwise the user message. Sends nothing.
     */
    public static String manualGateMessage(Id accountId) {
        // check-only: the log rows evaluateGate adds are dropped, opening a preview must not write Error_Log__c
        return evaluateGate(accountId, new List<Error_Log__c>()).message;
    }

    private static Gate evaluateGate(Id accountId, List<Error_Log__c> logs) {
        Gate g = new Gate();
        if (accountId == null) {
            g.message = 'No account was provided.';
            return g;
        }
        // access first: nothing about the record (existence, type, approval) is revealed to a user without edit access
        if (accountId.getSObjectType() != Account.SObjectType || !hasEditAccess(accountId)) {
            g.message = 'You do not have edit access to this account.';
            return g;
        }
        List<Account> rows = [
            SELECT Id, AccountNumber, CSR__c, Country__c, Partner_Function_Grouping__c,
                   RecordType.DeveloperName, Owner.Name, Owner.Email, Owner.IsActive
            FROM Account
            WHERE Id = :accountId
            WITH SYSTEM_MODE
        ];
        Account a = rows.isEmpty() ? null : rows[0];
        if (!isTarget(a)) {
            g.message = 'This is not a USA or Canada Sold-To branch account, so it cannot be sent to Finance.';
            return g;
        }
        Integer approvedCount = approvedCounts(new Set<Id>{ accountId }).get(accountId);
        if (approvedCount == null || approvedCount < 1) {
            g.message = 'The account has not been approved yet, so it cannot be sent to Finance.';
            return g;
        }
        String code = QuoteApproverService.countryCode(a.Country__c);
        Map<String, String> queueNames = new Map<String, String>();
        List<String> to = queueRecipients(new Set<String>{ code }, logs, queueNames).get(code);
        if (to == null || to.isEmpty()) {
            logs.add(log(a.Id, noRecipientMessage(a)));
            g.message = 'No Finance recipient is configured for ' + a.Country__c + '. Please contact your administrator.';
            return g;
        }
        g.acct = a;
        g.to = to;
        g.queueName = queueNames.get(code);
        return g;
    }

    /**
     * Preview version of the gate: same checks and messages as sendManual, and when it passes also the To and CC
     * lines exactly as the send builds them (queueRecipients, buildPending). Writes no Error_Log__c, sends nothing.
     */
    public static PreviewGate previewGate(Id accountId) {
        PreviewGate pg = new PreviewGate();
        Gate g = evaluateGate(accountId, new List<Error_Log__c>());
        pg.message = g.message;
        if (g.message != null) {
            return pg;
        }
        pg.toRecipients = String.isNotBlank(g.queueName)
            ? g.queueName + ' (' + String.join(g.to, ', ') + ')'
            : String.join(g.to, ', ');
        Map<String, String> csrEmail = csrEmails();
        Pending p = buildPending(g.acct, g.to, csrEmail, null);
        String ownerEmail = p.replyTo;
        String csrAddr = String.isBlank(g.acct.CSR__c) ? null : csrEmail.get(g.acct.CSR__c.trim().toLowerCase());
        List<String> lines = new List<String>();
        for (String addr : p.cc) {
            String name = null;
            if (ownerEmail != null && addr.equalsIgnoreCase(ownerEmail) && g.acct.Owner != null) {
                name = g.acct.Owner.Name;
            } else if (csrAddr != null && addr.equalsIgnoreCase(csrAddr)) {
                name = g.acct.CSR__c;
            }
            lines.add(String.isBlank(name) ? addr : name + ' <' + addr + '>');
        }
        pg.ccRecipients = String.join(lines, ', ');
        return pg;
    }

    /** Edit access of the running user (UserRecordAccess reflects sharing, so a read-only user is refused). */
    private static Boolean hasEditAccess(Id accountId) {
        Id userId = UserInfo.getUserId();
        List<UserRecordAccess> ura = [
            SELECT RecordId, HasEditAccess FROM UserRecordAccess
            WHERE UserId = :userId AND RecordId = :accountId
        ];
        return !ura.isEmpty() && ura[0].HasEditAccess == true;
    }

    /** One email to send: addresses and the files to attach. */
    private class Pending {
        Id accountId;
        List<String> to;
        List<String> cc;
        String replyTo;
        List<Id> versionIds;
    }

    /**
     * Builds and sends one message per Pending in a single sendEmail call. The Visualforce template renders
     * inside sendEmail, so SalesRecommendationNoticeController.renderAllowed is true only for that call.
     * Returns (when withAttachments) the failed Pendings that had attachments, for the retry; failures are logged.
     */
    private static List<Pending> deliver(List<Pending> items, Boolean withAttachments, List<Error_Log__c> logs, Set<Id> failedIds) {
        List<Pending> failedWithFiles = new List<Pending>();
        List<Messaging.SingleEmailMessage> messages = new List<Messaging.SingleEmailMessage>();
        List<Pending> sent = new List<Pending>();
        for (Pending p : items) {
            try {
                Messaging.SingleEmailMessage m = EmailServiceController.buildTemplatedEmail(
                    TEMPLATE, p.accountId, p.to, p.cc, null, p.replyTo);
                if (withAttachments && !p.versionIds.isEmpty()) {
                    m.setEntityAttachments(p.versionIds);
                }
                messages.add(m);
                sent.add(p);
            } catch (Exception e) {
                logs.add(log(p.accountId, e.getMessage()));
                failedIds.add(p.accountId);
            }
        }
        if (messages.isEmpty()) {
            return failedWithFiles;
        }
        List<Messaging.SendEmailResult> results;
        SalesRecommendationNoticeController.renderAllowed = true;
        try {
            results = Messaging.sendEmail(messages, false);
        } catch (Exception e) {
            logs.add(log(null, e.getMessage()));
            for (Pending p : sent) {
                failedIds.add(p.accountId);
            }
            return failedWithFiles;
        } finally {
            SalesRecommendationNoticeController.renderAllowed = false;
        }
        for (Integer i = 0; i < results.size(); i++) {
            Messaging.SendEmailResult r = results[i];
            if (!r.isSuccess() && !r.getErrors().isEmpty()) {
                logs.add(log(sent[i].accountId, r.getErrors()[0].getMessage()));
                failedIds.add(sent[i].accountId);
                if (withAttachments && !sent[i].versionIds.isEmpty()) {
                    failedWithFiles.add(sent[i]);
                }
            }
        }
        return failedWithFiles;
    }

    /** Automatic path: Branch + Sold-To + US/Canada + no SAP customer number yet. */
    @TestVisible
    private static Boolean isEligible(Account a) {
        return a != null && String.isBlank(a.AccountNumber) && isTarget(a);
    }

    /** Branch + Sold-To + US/Canada (the part of the gate shared by the automatic and manual paths). */
    private static Boolean isTarget(Account a) {
        if (a == null) {
            return false;
        }
        if (a.RecordType == null || !RECORD_TYPE_BRANCH.equals(a.RecordType.DeveloperName)) {
            return false;
        }
        if (!SOLD_TO.equals(a.Partner_Function_Grouping__c)) {
            return false;
        }
        String code = QuoteApproverService.countryCode(a.Country__c);
        return code != null && COUNTRIES.contains(code);
    }

    /**
     * Approved ProcessInstance count per account (an account without one is absent = 0 at the call site).
     * Rows are counted in Apex (a handful per account) instead of an aggregate query.
     */
    private static Map<Id, Integer> approvedCounts(Set<Id> ids) {
        if (approvedCountOverride != null) {
            return approvedCountOverride;
        }
        Map<Id, Integer> counts = new Map<Id, Integer>();
        for (ProcessInstance p : [
            SELECT TargetObjectId FROM ProcessInstance
            WHERE TargetObjectId IN :ids AND Status = 'Approved'
            WITH SYSTEM_MODE
        ]) {
            Integer n = counts.get(p.TargetObjectId);
            counts.put(p.TargetObjectId, n == null ? 1 : n + 1);
        }
        return counts;
    }

    // ------------------------------------------------------------------ recipients

    /**
     * Country code -> To addresses: the queue's email; if the queue has none, the emails of its active
     * direct user members. Countries without a matrix row / queue / address are absent from the map.
     */
    private static Map<String, List<String>> queueRecipients(Set<String> codes, List<Error_Log__c> logs) {
        return queueRecipients(codes, logs, new Map<String, String>());
    }

    /** queueNames receives country code -> queue name for countries whose To is the queue's own email address. */
    private static Map<String, List<String>> queueRecipients(Set<String> codes, List<Error_Log__c> logs, Map<String, String> queueNames) {
        if (queueEmailOverride != null) {
            return queueEmailOverride;
        }
        Map<String, List<String>> out = new Map<String, List<String>>();
        // newest row first: the first row seen per country wins
        Map<String, String> queueByCountry = new Map<String, String>();
        for (User_Matrix__c m : [
            SELECT Country__c, Queue_Name__c
            FROM User_Matrix__c
            WHERE ObjectName__c = :MATRIX_OBJECT AND Process_Name__c = :MATRIX_PROCESS
              AND IsActive__c = true AND Country__c IN :codes
            WITH SYSTEM_MODE
            ORDER BY LastModifiedDate DESC
        ]) {
            if (String.isNotBlank(m.Queue_Name__c) && !queueByCountry.containsKey(m.Country__c)) {
                queueByCountry.put(m.Country__c, m.Queue_Name__c.trim());
            }
        }
        if (queueByCountry.isEmpty()) {
            return out;
        }
        Set<String> names = new Set<String>(queueByCountry.values());
        Map<String, Group> byDevName = new Map<String, Group>();
        Map<String, Group> byName = new Map<String, Group>();
        for (Group g : [
            SELECT Id, DeveloperName, Name, Email FROM Group
            WHERE Type = 'Queue' AND (DeveloperName IN :names OR Name IN :names)
            WITH SYSTEM_MODE
        ]) {
            byDevName.put(g.DeveloperName, g);
            byName.put(g.Name, g);
        }
        Map<String, Group> queueByCountryGroup = new Map<String, Group>();
        Set<Id> noEmailGroups = new Set<Id>();
        for (String country : queueByCountry.keySet()) {
            String n = queueByCountry.get(country);
            Group g = byDevName.containsKey(n) ? byDevName.get(n) : byName.get(n);
            if (g == null) {
                continue;
            }
            queueByCountryGroup.put(country, g);
            if (String.isNotBlank(g.Email)) {
                out.put(country, new List<String>{ g.Email.trim() });
                queueNames.put(country, g.Name);
            } else {
                noEmailGroups.add(g.Id);
            }
        }
        if (!noEmailGroups.isEmpty()) {
            Map<Id, Set<Id>> usersByGroup = new Map<Id, Set<Id>>();
            Set<Id> userIds = new Set<Id>();
            for (GroupMember gm : [
                SELECT GroupId, UserOrGroupId FROM GroupMember
                WHERE GroupId IN :noEmailGroups
                WITH SYSTEM_MODE
            ]) {
                if (gm.UserOrGroupId.getSObjectType() == User.SObjectType) {
                    userIds.add(gm.UserOrGroupId);
                    if (!usersByGroup.containsKey(gm.GroupId)) {
                        usersByGroup.put(gm.GroupId, new Set<Id>());
                    }
                    usersByGroup.get(gm.GroupId).add(gm.UserOrGroupId);
                }
            }
            Map<Id, User> users = new Map<Id, User>([
                SELECT Id, Email FROM User
                WHERE Id IN :userIds AND IsActive = true
                WITH SYSTEM_MODE
            ]);
            for (String country : queueByCountryGroup.keySet()) {
                Group g = queueByCountryGroup.get(country);
                if (!noEmailGroups.contains(g.Id) || !usersByGroup.containsKey(g.Id)) {
                    continue;
                }
                Map<String, String> emails = new Map<String, String>();
                for (Id uid : usersByGroup.get(g.Id)) {
                    User u = users.get(uid);
                    if (u != null && String.isNotBlank(u.Email)) {
                        emails.put(u.Email.trim().toLowerCase(), u.Email.trim());
                    }
                }
                if (!emails.isEmpty()) {
                    out.put(country, emails.values());
                }
            }
        }
        return out;
    }

    private static void addCc(Map<String, String> cc, Set<String> toLower, String email) {
        if (String.isNotBlank(email) && !toLower.contains(email.trim().toLowerCase())) {
            cc.put(email.trim().toLowerCase(), email.trim());
        }
    }

    // ------------------------------------------------------------------ attachments

    /**
     * Files to attach for one account (also used by the email body, SalesRecommendationNoticeController):
     * latest version of every file of type one of the ATTACH_TYPES linked to the account, newest first, up to
     * MAX_FILES files and MAX_BYTES raw bytes in total. Files that do not fit are listed in skippedNames.
     * Never throws; empty selection on error.
     */
    public static Selection selectAttachments(Id accountId) {
        try {
            if (accountId != null) {
                Selection s = selectAll(new Set<Id>{ accountId }).get(accountId);
                if (s != null) {
                    return s;
                }
            }
        } catch (Exception e) {
            flush(new List<Error_Log__c>{ log(accountId, e.getMessage()) });
        }
        return new Selection();
    }

    /** Bulk version: two queries for all accounts (links, then versions). */
    private static Map<Id, Selection> selectAll(Set<Id> accountIds) {
        Map<Id, Selection> out = new Map<Id, Selection>();
        Map<Id, Set<Id>> accountsByDoc = new Map<Id, Set<Id>>();
        // links first: ContentDocumentLink cannot be used in a semi-join
        for (ContentDocumentLink l : [
            SELECT ContentDocumentId, LinkedEntityId FROM ContentDocumentLink
            WHERE LinkedEntityId IN :accountIds
            WITH SYSTEM_MODE
        ]) {
            if (!accountsByDoc.containsKey(l.ContentDocumentId)) {
                accountsByDoc.put(l.ContentDocumentId, new Set<Id>());
            }
            accountsByDoc.get(l.ContentDocumentId).add(l.LinkedEntityId);
        }
        Map<Id, Integer> usedBytes = new Map<Id, Integer>();
        for (Id a : accountIds) {
            out.put(a, new Selection());
            usedBytes.put(a, 0);
        }
        if (accountsByDoc.isEmpty()) {
            return out;
        }
        Set<Id> docIds = accountsByDoc.keySet();
        // only the Finance document types; other types and untyped files are neither attached nor listed
        for (ContentVersion cv : [
            SELECT Id, ContentDocumentId, Title, FileExtension, ContentSize, ContentVersion__c
            FROM ContentVersion
            WHERE ContentDocumentId IN :docIds AND IsLatest = true AND ContentVersion__c IN :ATTACH_TYPES
            WITH SYSTEM_MODE
            ORDER BY CreatedDate DESC, Id DESC
        ]) {
            String name = cv.Title + (String.isBlank(cv.FileExtension) ? '' : '.' + cv.FileExtension);
            Integer size = cv.ContentSize == null ? 0 : cv.ContentSize;
            for (Id accId : accountsByDoc.get(cv.ContentDocumentId)) {
                Selection s = out.get(accId);
                if (s == null) {
                    continue;
                }
                TypedFile tf = new TypedFile();
                tf.docType = cv.ContentVersion__c;
                tf.contentDocumentId = cv.ContentDocumentId;
                tf.title = cv.Title;
                tf.fileExtension = cv.FileExtension;
                tf.sizeBytes = size;
                tf.willAttach = !(s.versionIds.size() >= MAX_FILES || usedBytes.get(accId) + size > MAX_BYTES);
                s.allFiles.add(tf);
                if (!tf.willAttach) {
                    s.skippedNames.add(name);
                } else {
                    s.versionIds.add(cv.Id);
                    s.attachedNames.add(name);
                    usedBytes.put(accId, usedBytes.get(accId) + size);
                }
            }
        }
        return out;
    }

    // ------------------------------------------------------------------ logging

    private static Error_Log__c log(Id recordId, String message) {
        return ExceptionLogger.logError(CLASS_NAME, 'notify', 'EmailSendError',
            recordId == null ? null : String.valueOf(recordId), String.valueOf(message).left(255), true);
    }

    private static void flush(List<Error_Log__c> logs) {
        if (logs.isEmpty()) {
            return;
        }
        try {
            ExceptionLogger.logErrorList(logs);
        } catch (Exception ignore) {
            // logging must never fail the caller
        }
    }
}