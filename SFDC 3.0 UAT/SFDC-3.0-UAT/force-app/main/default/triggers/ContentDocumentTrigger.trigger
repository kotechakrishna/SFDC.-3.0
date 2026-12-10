trigger ContentDocumentTrigger on ContentDocument (before delete) {
    if (Trigger.isBefore && Trigger.isDelete) {
        AccountDocSyncHandler.preventCustomerDocDeletion(Trigger.old);
    }
}