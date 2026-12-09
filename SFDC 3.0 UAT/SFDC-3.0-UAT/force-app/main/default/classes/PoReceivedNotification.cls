/**
 * Account UFRS-27: emails the CSR, the Account approvers and the business head when an Opportunity
 * becomes PO Received (called from a record-triggered flow). One templated email per Opportunity,
 * all sent in a single Messaging.sendEmail call. Never throws: failures go to Error_Log__c.
 * Recipient queries run WITH SYSTEM_MODE (ignore the saving user's FLS and sharing) so the lookup is the
 * same for every user; the values are used only as email To addresses, never returned or shown.
 */
public with sharing class PoReceivedNotification {

    private static final String TEMPLATE = 'PO_Received_Notification';
    private static final String CLASS_NAME = 'PoReceivedNotification';
    private static final String MATRIX_OBJECT = 'Opportunity';
    private static final String MATRIX_PROCESS = 'PO Received - Business Head';

    /** Tests only: replaces CSR_Contact__mdt.getAll() (CMDT rows cannot be inserted in tests). */
    @TestVisible
    private static Map<String, CSR_Contact__mdt> csrOverride;

    @InvocableMethod(label='Send PO Received Notification' description='Emails the CSR, account approvers and business head when a PO is received on an Opportunity.' category='Email')
    public static void notify(List<Id> opportunityIds) {
        List<Error_Log__c> logs = new List<Error_Log__c>();
        try {
            if (opportunityIds == null || opportunityIds.isEmpty()) {
                return;
            }
            List<Opportunity> opps = [
                SELECT Id, LoB__c, Account.Country__c, Account.CSR__c,
                       Account.Approver_1__c, Account.Approver_1__r.Email, Account.Approver_1__r.IsActive,
                       Account.Approver_2__c, Account.Approver_2__r.Email, Account.Approver_2__r.IsActive,
                       Account.Approver_3__c, Account.Approver_3__r.Email, Account.Approver_3__r.IsActive
                FROM Opportunity WHERE Id IN :new Set<Id>(opportunityIds)
                WITH SYSTEM_MODE
            ];
            List<User_Matrix__c> matrix = [
                SELECT LOB__c, Country__c,
                       Approver1__r.Email, Approver1__r.IsActive,
                       Approver2__r.Email, Approver2__r.IsActive,
                       Approver3__r.Email, Approver3__r.IsActive
                FROM User_Matrix__c
                WHERE ObjectName__c = :MATRIX_OBJECT AND Process_Name__c = :MATRIX_PROCESS AND IsActive__c = true
                WITH SYSTEM_MODE
            ];
            Map<String, String> csrEmail = new Map<String, String>();
            for (CSR_Contact__mdt c : (csrOverride != null ? csrOverride : CSR_Contact__mdt.getAll()).values()) {
                if (c.Active__c && String.isNotBlank(c.Email__c) && String.isNotBlank(c.CSR_Name__c)) {
                    csrEmail.put(c.CSR_Name__c.trim().toLowerCase(), c.Email__c);
                }
            }

            List<Messaging.SingleEmailMessage> messages = new List<Messaging.SingleEmailMessage>();
            for (Opportunity o : opps) {
                Map<String, String> recipients = new Map<String, String>();
                Account a = o.Account;
                if (a != null) {
                    add(recipients, a.Approver_1__r);
                    add(recipients, a.Approver_2__r);
                    add(recipients, a.Approver_3__r);
                    if (String.isNotBlank(a.CSR__c)) {
                        add(recipients, csrEmail.get(a.CSR__c.trim().toLowerCase()));
                    }
                }
                String country = QuoteApproverService.countryCode(a?.Country__c);
                for (User_Matrix__c m : matrix) {
                    if (String.isNotBlank(o.LoB__c) && o.LoB__c.equals(m.LOB__c)
                        && (String.isBlank(m.Country__c) || m.Country__c.equals(country))) {
                        add(recipients, m.Approver1__r);
                        add(recipients, m.Approver2__r);
                        add(recipients, m.Approver3__r);
                    }
                }
                if (recipients.isEmpty()) {
                    continue;
                }
                try {
                    messages.add(EmailServiceController.buildTemplatedEmail(
                        TEMPLATE, o.Id, recipients.values(), null, null, null));
                } catch (Exception e) {
                    logs.add(log(o.Id, e.getMessage()));
                }
            }

            if (!messages.isEmpty()) {
                if (Limits.getEmailInvocations() >= Limits.getLimitEmailInvocations()) {
                    logs.add(log(null, 'Email invocation limit reached; PO received email not sent.'));
                } else {
                    List<Messaging.SendEmailResult> results = Messaging.sendEmail(messages, false);
                    for (Messaging.SendEmailResult r : results) {
                        if (!r.isSuccess() && !r.getErrors().isEmpty()) {
                            logs.add(log(null, r.getErrors()[0].getMessage()));
                        }
                    }
                }
            }
        } catch (Exception e) {
            logs.add(log(null, e.getMessage()));
        }
        if (!logs.isEmpty()) {
            try {
                ExceptionLogger.logErrorList(logs);
            } catch (Exception ignore) {
                // logging must never fail the flow
            }
        }
    }

    private static void add(Map<String, String> recipients, User u) {
        if (u != null && u.IsActive == true) {
            add(recipients, u.Email);
        }
    }

    private static void add(Map<String, String> recipients, String email) {
        if (String.isNotBlank(email)) {
            recipients.put(email.trim().toLowerCase(), email.trim());
        }
    }

    private static Error_Log__c log(Id oppId, String message) {
        return ExceptionLogger.logError(CLASS_NAME, 'notify', 'EmailSendError',
            oppId == null ? null : String.valueOf(oppId), String.valueOf(message).left(255), true);
    }
}