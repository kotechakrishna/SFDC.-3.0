/**
 * AccountOwnerChangeNotifyController
 * -----------------------------------
 * Apex support for the Account-only "Notify Contacts of Owner Change" Quick Action
 * (see quickActions/Account.Notify_Contacts_of_Owner_Change.quickAction-meta.xml and
 * lwc/notifyContactsOwnerChange). Lets a user (re)send the existing
 * Account_Owner_Change_Notification email on demand - most importantly for an owner
 * change that already happened where "Send notification email?" was answered No at
 * the time (see GenericOwnerManagerController.transferAccountOwners / updateOwners).
 *
 * Deliberately reuses, and never modifies, the existing Account Owner Change pieces:
 *  - Account.Previous_Owner__c / Account.OwnerId (Owner.Name) supply Previous Owner /
 *    Current Owner - the same fields the Save-time flow already stamps and merges into
 *    the email template (Previous_Owner__c is written by GenericOwnerManagerController
 *    on every owner change, whether or not the email was sent at the time, so it is
 *    already correct for this later, separate send).
 *  - AccountOwnerChangeNotifier.enqueueForAccounts is called as-is, unmodified; it
 *    already queries the Account's related Contacts (Email != null) and bulk-sends the
 *    same Account_Owner_Change_Notification template in batches of 10 via a
 *    self-re-enqueuing Queueable. That makes this action bulk-safe for any number of
 *    related Contacts even though it is only ever invoked for one Account at a time
 *    (the Quick Action's own record context) - no new email-sending code is introduced
 *    here, and the existing Account Owner Change functionality is untouched.
 *
 * Duplicate-send safety: this class intentionally adds no new "already notified"
 * tracking field on Account (kept minimal - Previous_Owner__c and a live Contact count
 * are enough to answer "is there anything to notify about right now"). The
 * notifyContactsOwnerChange LWC disables its Send button the moment it's clicked so one
 * click can only ever trigger one Apex call, and every eligibility check below (blank
 * Previous Owner / no current Owner / no emailable Contacts) is re-verified here in
 * sendNotification - never just trusted from the earlier getPreview call - so the same
 * guard applies no matter how this method ends up being invoked.
 */
public with sharing class AccountOwnerChangeNotifyController {

    /** Returned by getPreview: what the Quick Action panel shows before the user commits to Send. */
    public class NotifyPreview {
        @AuraEnabled public String accountName;
        @AuraEnabled public String previousOwnerName;
        @AuraEnabled public String currentOwnerName;
        @AuraEnabled public Integer contactCount;
        @AuraEnabled public Boolean eligible;
        @AuraEnabled public String ineligibleReason;
    }

    /** Returned by sendNotification: what the LWC toasts once the send has been queued. */
    public class NotifyResult {
        @AuraEnabled public Boolean success;
        @AuraEnabled public String message;
    }

    /**
     * Loads the Account's current Previous Owner / Current Owner and how many related
     * Contacts would receive the email, so the Quick Action panel can show it and disable
     * Send (with a clear, specific reason) when there is nothing sensible to notify about.
     */
    @AuraEnabled(cacheable=true)
    public static NotifyPreview getPreview(Id accountId) {
        try {
            AccountSnapshot snap = loadSnapshot(accountId);
            NotifyPreview preview = new NotifyPreview();
            preview.accountName = snap.acc.Name;
            preview.previousOwnerName = snap.acc.Previous_Owner__c;
            preview.currentOwnerName = snap.currentOwnerName;
            preview.contactCount = snap.contactCount;
            preview.eligible = String.isBlank(snap.ineligibleReason);
            preview.ineligibleReason = snap.ineligibleReason;
            return preview;
        } catch (AuraHandledException ahe) {
            throw ahe;
        } catch (Exception e) {
            throw new AuraHandledException('Error loading owner change details: ' + e.getMessage());
        }
    }

    /**
     * Re-validates eligibility (never trusts the earlier getPreview call alone) and, only
     * when eligible, queues the existing Account_Owner_Change_Notification email to this
     * Account's related Contacts via AccountOwnerChangeNotifier - unmodified, so it behaves
     * identically (same template, same merge fields, same batching) to a Save-time send.
     */
    @AuraEnabled(cacheable=true)
    public static NotifyResult sendNotification(Id accountId) {
        try {
            AccountSnapshot snap = loadSnapshot(accountId);
            if (String.isNotBlank(snap.ineligibleReason)) {
                throw new AuraHandledException(snap.ineligibleReason);
            }

            AccountOwnerChangeNotifier.enqueueForAccounts(new Set<Id>{ accountId });

            NotifyResult result = new NotifyResult();
            result.success = true;
            result.message = 'Owner change notification queued for ' + snap.contactCount
                + (snap.contactCount == 1 ? ' related contact.' : ' related contacts.');
            return result;
        } catch (AuraHandledException ahe) {
            throw ahe;
        } catch (Exception e) {
            throw new AuraHandledException('Error sending owner change notification: ' + e.getMessage());
        }
    }

    // ==================================================================================
    // Shared lookup
    // ==================================================================================

    private class AccountSnapshot {
        Account acc;
        String currentOwnerName;
        Integer contactCount;
        String ineligibleReason; // blank/null = eligible to send
    }

    /**
     * One bulk-safe read of everything both public methods need: the Account itself (for
     * Previous Owner / Current Owner) and a count of related Contacts eligible for the
     * email - taken from AccountOwnerChangeNotifier.countRecipients (direct Contacts plus
     * active AccountContactRelation Contacts, with an email), so this preview count always
     * matches what will actually be emailed. Single-Account by design (the Quick Action's own record context); every
     * query here is still a plain bulk-shaped SOQL (no loop), matching this codebase's
     * bulk-safety conventions even though only one Id is ever passed in practice.
     */
    private static AccountSnapshot loadSnapshot(Id accountId) {
        if (accountId == null) {
            throw new AuraHandledException('No Account was provided.');
        }
        List<Account> accounts = [
            SELECT Id, Name, OwnerId, Owner.Name, Previous_Owner__c
            FROM Account
            WHERE Id = :accountId
            WITH USER_MODE
            LIMIT 1
        ];
        if (accounts.isEmpty()) {
            throw new AuraHandledException('Account not found, or you do not have access to it.');
        }

        AccountSnapshot snap = new AccountSnapshot();
        snap.acc = accounts[0];
        snap.currentOwnerName = snap.acc.Owner != null ? snap.acc.Owner.Name : null;
        // direct + AccountContactRelation Contacts - exactly what enqueueForAccounts will email
        snap.contactCount = AccountOwnerChangeNotifier.countRecipients(new Set<Id>{ accountId });

        if (String.isBlank(snap.acc.Previous_Owner__c)) {
            snap.ineligibleReason = 'This Account has no Previous Owner on record yet - its owner has never been changed, so there is nothing to notify Contacts about.';
        } else if (snap.currentOwnerName == null) {
            snap.ineligibleReason = 'This Account currently has no Owner set, so the notification cannot be sent.';
        } else if (snap.contactCount == 0) {
            snap.ineligibleReason = 'No related Contacts with an email address were found for this Account, so there is nothing to send.';
        }
        return snap;
    }
}