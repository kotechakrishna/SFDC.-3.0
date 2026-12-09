/**
 * Account UFRS-30: emails the Account approvers and the CSR when Finance approves a Credit Management Detail
 * (called from the Credit Management Detail approval flow). One templated email per record, all sent in a
 * single Messaging.sendEmail call. Reply-To is the Finance approver from User Matrix. Never throws:
 * failures go to Error_Log__c. Queries run WITH SYSTEM_MODE (same result for every user); the values are
 * used only as email addresses, never returned or shown.
 */
public with sharing class FinanceApprovalNotifier {

    private static final String TEMPLATE = 'CMD_Finance_Approval_Notice';
    private static final String CLASS_NAME = 'FinanceApprovalNotifier';
    private static final String MATRIX_OBJECT = 'Credit_Management_Detail__c';
    private static final String MATRIX_PROCESS = 'Credit Line and Payment Terms Approval';

    /** Tests only: replaces CSR_Contact__mdt.getAll() (CMDT rows cannot be inserted in tests). */
    @TestVisible
    private static Map<String, CSR_Contact__mdt> csrOverride;

    @InvocableMethod(label='Send Finance Approval Notification' description='Emails the account approvers and CSR when Finance approves a Credit Management Detail.' category='Email')
    public static void notify(List<Id> creditDetailIds) {
        List<Error_Log__c> logs = new List<Error_Log__c>();
        try {
            if (creditDetailIds == null || creditDetailIds.isEmpty()) {
                return;
            }
            Set<Id> ids = new Set<Id>();
            for (Id i : creditDetailIds) {
                if (i != null) {
                    ids.add(i);
                }
            }
            if (ids.isEmpty()) {
                return;
            }
            List<Credit_Management_Detail__c> details = [
                SELECT Id, Account__r.Country__c, Account__r.CSR__c,
                       Account__r.Approver_1__r.Email, Account__r.Approver_1__r.IsActive,
                       Account__r.Approver_2__r.Email, Account__r.Approver_2__r.IsActive,
                       Account__r.Approver_3__r.Email, Account__r.Approver_3__r.IsActive
                FROM Credit_Management_Detail__c WHERE Id IN :ids
                WITH SYSTEM_MODE
            ];
            List<User_Matrix__c> matrix = [
                SELECT Country__c, Approver1__r.Email, Approver1__r.IsActive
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
            for (Credit_Management_Detail__c d : details) {
                Map<String, String> recipients = new Map<String, String>();
                Account a = d.Account__r;
                String replyTo = null;
                if (a != null) {
                    add(recipients, a.Approver_1__r);
                    add(recipients, a.Approver_2__r);
                    add(recipients, a.Approver_3__r);
                    if (String.isNotBlank(a.CSR__c)) {
                        add(recipients, csrEmail.get(a.CSR__c.trim().toLowerCase()));
                    }
                    String raw = a.Country__c;
                    String code = QuoteApproverService.countryCode(raw);
                    for (User_Matrix__c m : matrix) {
                        if (m.Country__c != null && (m.Country__c.equals(raw) || m.Country__c.equals(code))
                            && m.Approver1__r != null && m.Approver1__r.IsActive == true
                            && String.isNotBlank(m.Approver1__r.Email)) {
                            replyTo = m.Approver1__r.Email.trim();
                            break;
                        }
                    }
                }
                if (recipients.isEmpty()) {
                    logs.add(log(d.Id, 'No active approver or CSR email for Credit Management Detail'));
                    continue;
                }
                try {
                    messages.add(EmailServiceController.buildTemplatedEmail(
                        TEMPLATE, d.Id, recipients.values(), null, null, replyTo));
                } catch (Exception e) {
                    logs.add(log(d.Id, e.getMessage()));
                }
            }

            if (!messages.isEmpty()) {
                if (Limits.getEmailInvocations() >= Limits.getLimitEmailInvocations()) {
                    logs.add(log(null, 'Email invocation limit reached; finance approval email not sent.'));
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

    private static Error_Log__c log(Id recordId, String message) {
        return ExceptionLogger.logError(CLASS_NAME, 'notify', 'EmailSendError',
            recordId == null ? null : String.valueOf(recordId), String.valueOf(message).left(255), true);
    }
}