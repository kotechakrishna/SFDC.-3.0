trigger ContentDocumentLinkTrigger on ContentDocumentLink (after insert) {
    if (Trigger.isAfter && Trigger.isInsert) {
        AccountDocSyncHandler.syncAccountDocsToOpportunities(Trigger.new);
        OppOrderDocSyncHandler.syncOppDocsToOrders(Trigger.new);
    }
}