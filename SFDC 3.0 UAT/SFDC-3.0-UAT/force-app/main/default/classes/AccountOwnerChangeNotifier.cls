/**
 * Sends the Account_Owner_Change_Customer email template (standard blue email card) to every
 * Contact related to a reassigned Account (direct Contacts and AccountContactRelation), once the Account's owner change (and its
 * Previous_Owner__c field, which the template shows) has actually committed.
 *
 * The template is a Visualforce template (recipient = Contact, relatedTo = Account), so it reads
 * the new owner's name / email / phone straight from relatedTo.Owner - no text substitution.
 * Each email goes out under the new owner's name with the new owner's email as reply-to.
 * Failed sends are written to Error_Log__c.
 * misc-01: replaced the classic Account_Owner_Change_Notification template (kept, marked retired).
 *
 * Runs as a chained Queueable, not inline in the reassignment transaction, because
 * Messaging.sendEmail is limited to 10 invocations per Apex transaction - a limit easily
 * exceeded once a bulk reassignment's related Contacts are combined. Each execution sends at
 * most BATCH_SIZE emails and re-enqueues itself with whatever Contacts are left, so the
 * notification stays bulk-safe regardless of how many Accounts were reassigned.
 * The sending user needs Apex class access to EmailCardController (template component).
 */
public with sharing class AccountOwnerChangeNotifier implements Queueable {
    private static final String TEMPLATE_DEVELOPER_NAME = 'Account_Owner_Change_Customer';
    private static final Integer BATCH_SIZE = 10;

    /** One email to send: a Contact and the reassigned Account it is about. */
    @TestVisible
    private class Recipient {
        public Id contactId;
        public Id accountId;
        public Recipient(Id contactId, Id accountId) {
            this.contactId = contactId;
            this.accountId = accountId;
        }
    }

    private List<Recipient> contacts;

    private AccountOwnerChangeNotifier(List<Recipient> contacts) {
        this.contacts = contacts;
    }

    /**
     * Queues the notification for every Contact related to the given Accounts - direct Contacts
     * (Contact.AccountId) plus Contacts related through an active AccountContactRelation.
     * One email per Contact per reassigned Account (a Contact found both ways is sent once).
     * No-op if there are none.
     */
    public static void enqueueForAccounts(Set<Id> accountIds) {
        if (accountIds == null || accountIds.isEmpty()) {
            return;
        }
        List<Recipient> recipients = collectRecipients(accountIds);
        if (recipients.isEmpty()) {
            return;
        }
        System.enqueueJob(new AccountOwnerChangeNotifier(recipients));
    }

    /** Number of emails enqueueForAccounts would send for these Accounts (same recipient rules). */
    public static Integer countRecipients(Set<Id> accountIds) {
        if (accountIds == null || accountIds.isEmpty()) {
            return 0;
        }
        return collectRecipients(accountIds).size();
    }

    @TestVisible
    private static List<Recipient> collectRecipients(Set<Id> accountIds) {
        Map<String, Recipient> recipientByKey = new Map<String, Recipient>();
        for (Contact c : [
            SELECT Id, AccountId
            FROM Contact
            WHERE AccountId IN :accountIds AND Email != null
            WITH USER_MODE
        ]) {
            recipientByKey.put('' + c.Id + c.AccountId, new Recipient(c.Id, c.AccountId));
        }
        for (AccountContactRelation acr : [
            SELECT ContactId, AccountId
            FROM AccountContactRelation
            WHERE AccountId IN :accountIds AND IsActive = true AND Contact.Email != null
            WITH USER_MODE
        ]) {
            String key = '' + acr.ContactId + acr.AccountId;
            if (!recipientByKey.containsKey(key)) {
                recipientByKey.put(key, new Recipient(acr.ContactId, acr.AccountId));
            }
        }
        return recipientByKey.values();
    }

    public void execute(QueueableContext context) {
        if (contacts == null || contacts.isEmpty()) {
            return;
        }
        List<EmailTemplate> templates = [
            SELECT Id
            FROM EmailTemplate
            WHERE DeveloperName = :TEMPLATE_DEVELOPER_NAME AND IsActive = true
            LIMIT 1
        ];
        if (templates.isEmpty()) {
            return;
        }
        Id templateId = templates[0].Id;

        Integer sendCount = Math.min(BATCH_SIZE, contacts.size());

        // Current owner for every Account in this batch - one bulk query, not per Contact.
        Set<Id> accountIdsInBatch = new Set<Id>();
        for (Integer i = 0; i < sendCount; i++) {
            accountIdsInBatch.add(contacts[i].accountId);
        }
        Map<Id, Account> accountById = new Map<Id, Account>([
            SELECT Id, Owner.Name, Owner.Email
            FROM Account
            WHERE Id IN :accountIdsInBatch
            WITH USER_MODE
        ]);

        List<Messaging.SingleEmailMessage> emails = new List<Messaging.SingleEmailMessage>();
        List<Recipient> sentTo = new List<Recipient>();
        for (Integer i = 0; i < sendCount; i++) {
            Recipient c = contacts[i];
            Account acc = accountById.get(c.accountId);
            Messaging.SingleEmailMessage email = new Messaging.SingleEmailMessage();
            email.setTemplateId(templateId);
            email.setTargetObjectId(c.contactId);
            email.setWhatId(c.accountId);
            email.setSaveAsActivity(false);
            if (acc != null && acc.Owner != null) {
                if (String.isNotBlank(acc.Owner.Name)) {
                    email.setSenderDisplayName(acc.Owner.Name);
                }
                if (String.isNotBlank(acc.Owner.Email)) {
                    email.setReplyTo(acc.Owner.Email);
                }
            }
            emails.add(email);
            sentTo.add(c);
        }
        try {
            logFailures(Messaging.sendEmail(emails, false), sentTo);
        } catch (Exception e) {
            // e.g. the template cannot render for the sending user - log it, still continue the chain
            logFailures(null, sentTo, e.getMessage());
        }

        if (contacts.size() > sendCount && !Test.isRunningTest()) {
            List<Recipient> remaining = new List<Recipient>();
            for (Integer i = sendCount; i < contacts.size(); i++) {
                remaining.add(contacts[i]);
            }
            System.enqueueJob(new AccountOwnerChangeNotifier(remaining));
        }
    }

    private static void logFailures(List<Messaging.SendEmailResult> results, List<Recipient> sentTo) {
        logFailures(results, sentTo, null);
    }

    /**
     * One Error_Log__c row per failed send (results null = the whole send threw: every Contact
     * gets failureMessage). Logging never fails the job.
     */
    @TestVisible
    private static void logFailures(List<Messaging.SendEmailResult> results, List<Recipient> sentTo, String failureMessage) {
        List<Error_Log__c> logs = new List<Error_Log__c>();
        for (Integer i = 0; i < sentTo.size(); i++) {
            String message = failureMessage;
            if (results != null) {
                if (i >= results.size() || results[i].isSuccess()) {
                    continue;
                }
                List<Messaging.SendEmailError> errs = results[i].getErrors();
                message = (errs != null && !errs.isEmpty()) ? errs[0].getMessage() : 'Unknown send failure.';
            }
            logs.add(ExceptionLogger.logError(
                'AccountOwnerChangeNotifier', 'execute', 'EmailSendError',
                String.valueOf(sentTo[i].contactId),(TEMPLATE_DEVELOPER_NAME + ': ' + message).left(255), true
            ));
        }
        if (!logs.isEmpty()) {
            try {
                ExceptionLogger.logErrorList(logs);
            } catch (Exception ignore) {
                // logging must never fail the notification job
            }
        }
    }
}