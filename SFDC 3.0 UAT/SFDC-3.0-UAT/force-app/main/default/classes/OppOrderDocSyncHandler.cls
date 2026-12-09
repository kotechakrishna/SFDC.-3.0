public without sharing class OppOrderDocSyncHandler {

    public static void syncOppDocsToOrders(List<ContentDocumentLink> newLinks) {
        Set<Id> oppIds = new Set<Id>();
        Map<Id, List<Id>> oppToDocIds = new Map<Id, List<Id>>();

        for (ContentDocumentLink cdl : newLinks) {
            if (cdl.LinkedEntityId.getSObjectType() == Opportunity.SObjectType) {
                oppIds.add(cdl.LinkedEntityId);
                if (!oppToDocIds.containsKey(cdl.LinkedEntityId)) {
                    oppToDocIds.put(cdl.LinkedEntityId, new List<Id>());
                }
                oppToDocIds.get(cdl.LinkedEntityId).add(cdl.ContentDocumentId);
            }
        }

        if (oppIds.isEmpty()) {
            return;
        }

        Map<Id, List<Id>> oppToOrderIds = new Map<Id, List<Id>>();
        for (Order__c ord : [
            SELECT Id, Opportunity__c
            FROM Order__c
            WHERE Opportunity__c IN :oppIds
        ]) {
            if (!oppToOrderIds.containsKey(ord.Opportunity__c)) {
                oppToOrderIds.put(ord.Opportunity__c, new List<Id>());
            }
            oppToOrderIds.get(ord.Opportunity__c).add(ord.Id);
        }

        if (oppToOrderIds.isEmpty()) {
            return;
        }

        Set<Id> allDocIds = new Set<Id>();
        for (List<Id> docIds : oppToDocIds.values()) {
            allDocIds.addAll(docIds);
        }
        Set<Id> inheritedDocIds = getInheritedDocIds(allDocIds);
        Set<Id> allOrderIds = new Set<Id>();
        for (List<Id> orderIds : oppToOrderIds.values()) {
            allOrderIds.addAll(orderIds);
        }

        Set<String> existingLinks = new Set<String>();
        for (ContentDocumentLink existing : [
            SELECT ContentDocumentId, LinkedEntityId
            FROM ContentDocumentLink
            WHERE ContentDocumentId IN :allDocIds AND LinkedEntityId IN :allOrderIds
        ]) {
            existingLinks.add('' + existing.ContentDocumentId + existing.LinkedEntityId);
        }

        List<ContentDocumentLink> linksToInsert = new List<ContentDocumentLink>();
        for (Id oppId : oppToDocIds.keySet()) {
            List<Id> orderIds = oppToOrderIds.get(oppId);
            if (orderIds == null) {
                continue;
            }
            for (Id docId : oppToDocIds.get(oppId)) {
                for (Id orderId : orderIds) {
                    String key = '' + docId + orderId;
                    if (!inheritedDocIds.contains(docId) && !existingLinks.contains(key)) {
                        linksToInsert.add(new ContentDocumentLink(
                            ContentDocumentId = docId,
                            LinkedEntityId = orderId,
                            ShareType = 'V',
                            Visibility = 'AllUsers'
                        ));
                    }
                }
            }
        }

        if (!linksToInsert.isEmpty()) {
            insert linksToInsert;
        }
    }

    public static void syncExistingDocsToOrders(Map<Id, Id> oppIdToOrderId) {
        if (oppIdToOrderId.isEmpty()) {
            return;
        }

        Set<String> existingLinks = new Set<String>();
        List<ContentDocumentLink> oppDocLinks = [
            SELECT ContentDocumentId, LinkedEntityId
            FROM ContentDocumentLink
            WHERE LinkedEntityId IN :oppIdToOrderId.keySet()
        ];

        if (oppDocLinks.isEmpty()) {
            return;
        }

        Set<Id> docIds = new Set<Id>();
        for (ContentDocumentLink cdl : oppDocLinks) {
            docIds.add(cdl.ContentDocumentId);
        }
        Set<Id> inheritedDocIds = getInheritedDocIds(docIds);
        Set<Id> orderIds = new Set<Id>(oppIdToOrderId.values());

        for (ContentDocumentLink existing : [
            SELECT ContentDocumentId, LinkedEntityId
            FROM ContentDocumentLink
            WHERE ContentDocumentId IN :docIds AND LinkedEntityId IN :orderIds
        ]) {
            existingLinks.add('' + existing.ContentDocumentId + existing.LinkedEntityId);
        }

        List<ContentDocumentLink> linksToInsert = new List<ContentDocumentLink>();
        for (ContentDocumentLink cdl : oppDocLinks) {
            Id orderId = oppIdToOrderId.get(cdl.LinkedEntityId);
            if (orderId == null) {
                continue;
            }
            String key = '' + cdl.ContentDocumentId + orderId;
            if (!inheritedDocIds.contains(cdl.ContentDocumentId) && !existingLinks.contains(key)) {
                linksToInsert.add(new ContentDocumentLink(
                    ContentDocumentId = cdl.ContentDocumentId,
                    LinkedEntityId = orderId,
                    ShareType = 'V',
                    Visibility = 'AllUsers'
                ));
            }
        }

        if (!linksToInsert.isEmpty()) {
            insert linksToInsert;
        }
    }

    // Files that reached the Opportunity from its Lead, Account or Contact (still linked there) must not go to the Order.
    private static Set<Id> getInheritedDocIds(Set<Id> docIds) {
        Set<Id> inheritedDocIds = new Set<Id>();
        for (ContentDocumentLink cdl : [
            SELECT ContentDocumentId, LinkedEntityId
            FROM ContentDocumentLink
            WHERE ContentDocumentId IN :docIds
            WITH SYSTEM_MODE
        ]) {
            Schema.SObjectType linkedType = cdl.LinkedEntityId.getSObjectType();
            if (
                linkedType == Account.SObjectType ||
                linkedType == Contact.SObjectType ||
                linkedType == Lead.SObjectType
            ) {
                inheritedDocIds.add(cdl.ContentDocumentId);
            }
        }
        return inheritedDocIds;
    }
}