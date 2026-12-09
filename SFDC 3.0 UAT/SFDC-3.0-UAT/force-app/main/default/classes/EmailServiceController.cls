/**
 * EmailServiceController
 * Shared helpers for backend emails:
 *  - sendEmail(...)            existing template-message builder (Birthday / Lead reminder / Request Documents)
 *  - applySender(...)          stamps the notification Org-Wide Email Address (Label.Notification_Sender_Address)
 *  - buildTemplatedEmail(...)  / sendTemplated(...)   send a stored email template for a record
 *  - sendTemplatedEmails(...)  invocable for flows ("Send Templated Email")
 */
public with sharing class EmailServiceController {

    public class EmailServiceException extends Exception {}

    private static final String CLASS_NAME = 'EmailServiceController';

    // Per-transaction caches (one lookup per template / one OWEA lookup)
    private static Map<String, Id> templateIdByName = new Map<String, Id>();
    private static Boolean senderResolved = false;
    private static Id senderOweaId;
    // Tests only: replaces the label value (labels can't be changed in a test).
    @TestVisible
    private static String senderAddressOverride;

    public static  Messaging.SingleEmailMessage sendEmail(Id emailTemplateId,Id targetObjId, String toAddress, String ccAddress){

        Messaging.SingleEmailMessage message = new Messaging.SingleEmailMessage();
            message.setToAddresses(new String[] {toAddress});
            if(ccAddress != null && ccAddress !=''){
                message.setCcAddresses(new String[] {ccAddress});
            }
            message.setTemplateId(emailTemplateId);
            message.setTargetObjectId(targetObjId);
        	message.setTreatTargetObjectAsRecipient(false);
            return message;
    }

    /**
     * Sets the notification sender (Org-Wide Email Address named by Label.Notification_Sender_Address)
     * on the message. A blank label or an address that is not an Org-Wide Email Address leaves the
     * message unchanged (sent as the running user, as before). Cannot be combined with
     * setSenderDisplayName.
     */
    public static void applySender(Messaging.SingleEmailMessage message) {
        if (message == null) {
            return;
        }
        Id oweaId = notificationSenderId();
        if (oweaId != null) {
            message.setOrgWideEmailAddressId(oweaId);
        }
    }

    /**
     * Builds a message that renders the stored template for whatId. The recipient is only the
     * To/CC addresses: the template target is the running user (treatTargetObjectAsRecipient false)
     * and nothing is logged as an activity.
     * senderDisplayName blank -> notification OWEA (applySender). senderDisplayName set -> that
     * display name (+ replyTo) is used and the OWEA is NOT applied (they cannot coexist).
     * Throws EmailServiceException when the template is unknown or there is no To address.
     */
    public static Messaging.SingleEmailMessage buildTemplatedEmail(
        String templateDeveloperName, Id whatId, List<String> toAddresses, List<String> ccAddresses,
        String senderDisplayName, String replyTo
    ) {
        List<String> toList = cleanAddresses(toAddresses);
        if (toList.isEmpty()) {
            throw new EmailServiceException('No To address.');
        }
        Id tplId = resolveTemplateId(templateDeveloperName);
        if (tplId == null) {
            throw new EmailServiceException('Email template not found: ' + templateDeveloperName);
        }
        Messaging.SingleEmailMessage message = new Messaging.SingleEmailMessage();
        message.setTemplateId(tplId);
        message.setTargetObjectId(UserInfo.getUserId());
        message.setTreatTargetObjectAsRecipient(false);
        message.setWhatId(whatId);
        message.setSaveAsActivity(false);
        message.setToAddresses(toList);
        List<String> ccList = cleanAddresses(ccAddresses);
        if (!ccList.isEmpty()) {
            message.setCcAddresses(ccList);
        }
        if (String.isNotBlank(senderDisplayName)) {
            message.setSenderDisplayName(senderDisplayName);
            if (String.isNotBlank(replyTo)) {
                message.setReplyTo(replyTo);
            }
        } else {
            applySender(message);
            if (String.isNotBlank(replyTo)) {
                message.setReplyTo(replyTo);
            }
        }
        return message;
    }

    /** Builds one templated message and sends it (allOrNone false); the caller inspects the result. */
    public static Messaging.SendEmailResult[] sendTemplated(
        String templateDeveloperName, Id whatId, List<String> toAddresses, List<String> ccAddresses,
        String senderDisplayName, String replyTo
    ) {
        Messaging.SingleEmailMessage message = buildTemplatedEmail(
            templateDeveloperName, whatId, toAddresses, ccAddresses, senderDisplayName, replyTo
        );
        return Messaging.sendEmail(new List<Messaging.SingleEmailMessage>{ message }, false);
    }

    // ---- Flow bridge ----

    public class EmailRequest {
        @InvocableVariable(label='Template Developer Name' description='DeveloperName of the email template' required=true)
        public String templateDeveloperName;
        @InvocableVariable(label='Record Id' description='Record the template renders for (the template relatedTo record)' required=true)
        public Id recordId;
        @InvocableVariable(label='To Addresses' description='Comma or semicolon separated; rows without a To address are skipped' required=false)
        public String toAddresses;
        @InvocableVariable(label='CC Addresses' description='Comma or semicolon separated' required=false)
        public String ccAddresses;
    }

    public class EmailResponse {
        @InvocableVariable(label='Is Success')
        public Boolean isSuccess;
        @InvocableVariable(label='Error Message')
        public String errorMessage;
    }

    /**
     * One Response per Request, same order. Never throws: a bad row (no To, unknown template, send
     * error) comes back as isSuccess=false + errorMessage and is logged to Error_Log__c; the other
     * rows are still sent. All messages go out in ONE Messaging.sendEmail call (allOrNone false).
     * A row with no To address is skipped and reported as success=false, 'No To address.'.
     */
    @InvocableMethod(label='Send Templated Email' description='Sends a stored email template for a record to the given To/CC addresses (sender = notification address).' category='Email')
    public static List<EmailResponse> sendTemplatedEmails(List<EmailRequest> requests) {
        List<EmailResponse> responses = new List<EmailResponse>();
        List<Messaging.SingleEmailMessage> messages = new List<Messaging.SingleEmailMessage>();
        List<Integer> messageRow = new List<Integer>();
        List<Error_Log__c> logs = new List<Error_Log__c>();

        for (Integer i = 0; i < requests.size(); i++) {
            EmailRequest req = requests[i];
            EmailResponse res = new EmailResponse();
            res.isSuccess = false;
            responses.add(res);
            try {
                messages.add(buildTemplatedEmail(
                    req.templateDeveloperName, req.recordId,
                    splitAddresses(req.toAddresses), splitAddresses(req.ccAddresses), null, null
                ));
                messageRow.add(i);
            } catch (Exception e) {
                res.errorMessage = e.getMessage();
                logs.add(errorLog(req, res.errorMessage));
            }
        }

        if (!messages.isEmpty()) {
            try {
                List<Messaging.SendEmailResult> results = Messaging.sendEmail(messages, false);
                for (Integer j = 0; j < messageRow.size(); j++) {
                    EmailResponse res = responses[messageRow[j]];
                    Messaging.SendEmailResult result = results[j];
                    if (result.isSuccess()) {
                        res.isSuccess = true;
                    } else {
                        List<Messaging.SendEmailError> errs = result.getErrors();
                        res.errorMessage = (errs != null && !errs.isEmpty()) ? errs[0].getMessage() : 'Unknown send failure.';
                        logs.add(errorLog(requests[messageRow[j]], res.errorMessage));
                    }
                }
            } catch (Exception e) {
                for (Integer rowIndex : messageRow) {
                    responses[rowIndex].errorMessage = e.getMessage();
                    logs.add(errorLog(requests[rowIndex], e.getMessage()));
                }
            }
        }

        if (!logs.isEmpty()) {
            try {
                ExceptionLogger.logErrorList(logs);
            } catch (Exception ignore) {
                // logging must never fail the flow
            }
        }
        return responses;
    }

    // ---- helpers ----

    private static Error_Log__c errorLog(EmailRequest req, String message) {
        return ExceptionLogger.logError(
            CLASS_NAME, 'sendTemplatedEmails', 'EmailSendError',
            req.recordId == null ? null : String.valueOf(req.recordId),
            (req.templateDeveloperName + ': ' + message).left(255), true
        );
    }

    /** Splits a comma/semicolon separated string into trimmed, de-duplicated addresses. */
    @TestVisible
    private static List<String> splitAddresses(String raw) {
        if (String.isBlank(raw)) {
            return new List<String>();
        }
        return cleanAddresses(raw.split('[,;]'));
    }

    private static List<String> cleanAddresses(List<String> raw) {
        List<String> result = new List<String>();
        if (raw == null) {
            return result;
        }
        Set<String> seen = new Set<String>();
        for (String address : raw) {
            if (String.isBlank(address)) {
                continue;
            }
            String trimmed = address.trim();
            if (seen.add(trimmed.toLowerCase())) {
                result.add(trimmed);
            }
        }
        return result;
    }

    private static Id resolveTemplateId(String developerName) {
        if (String.isBlank(developerName)) {
            return null;
        }
        if (!templateIdByName.containsKey(developerName)) {
            templateIdByName.put(developerName, new Lookup().templateId(developerName));
        }
        return templateIdByName.get(developerName);
    }

    private static Id notificationSenderId() {
        if (!senderResolved) {
            senderResolved = true;
            String senderAddress = senderAddressOverride != null ? senderAddressOverride : Label.Notification_Sender_Address;
            if (String.isNotBlank(senderAddress)) {
                senderOweaId = new Lookup().oweaId(senderAddress.trim());
            }
        }
        return senderOweaId;
    }

    /**
     * without sharing on purpose: only resolves the Id of a template / Org-Wide Email Address by its
     * stable name (no record data is returned to the caller), so users who cannot see the folder or
     * the OWEA through sharing still get the same sender and template as everyone else.
     */
    private without sharing class Lookup {
        public Id templateId(String developerName) {
            List<EmailTemplate> rows = [
                SELECT Id FROM EmailTemplate
                WHERE DeveloperName = :developerName AND IsActive = true
                LIMIT 1
            ];
            return rows.isEmpty() ? null : rows[0].Id;
        }

        public Id oweaId(String address) {
            List<OrgWideEmailAddress> rows = [
                SELECT Id FROM OrgWideEmailAddress WHERE Address = :address LIMIT 1
            ];
            return rows.isEmpty() ? null : rows[0].Id;
        }
    }
}