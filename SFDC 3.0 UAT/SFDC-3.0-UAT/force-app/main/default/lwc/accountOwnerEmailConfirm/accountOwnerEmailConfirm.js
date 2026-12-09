import LightningModal from 'lightning/modal';

/**
 * Yes/No confirmation shown before an Account Owner reassignment actually changes OwnerId,
 * asking whether to email the Account's related Contacts about the change. Reused by both the
 * bkr (Account Owner Reassignment) and genericOwnerManager (Generic Owner Manager, Account only)
 * LWCs so the prompt and its wording stay identical in both places.
 *
 * open() resolves to true (Yes), false (No), or undefined if dismissed without a choice
 * (backdrop click, Esc, or the header's close button) - callers should treat undefined as
 * "cancel the whole reassignment", not as "No".
 */
export default class AccountOwnerEmailConfirm extends LightningModal {
    handleYes() {
        this.close(true);
    }

    handleNo() {
        this.close(false);
    }
}