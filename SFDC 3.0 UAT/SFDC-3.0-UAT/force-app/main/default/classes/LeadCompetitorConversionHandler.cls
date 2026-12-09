// On Lead conversion, carries the Lead's competitors to the converted Account and Opportunity
// through the common junction Opportunity_Competitor__c (label: Competitor Information).
// Competitor__c is master data and is never modified here.
public without sharing class LeadCompetitorConversionHandler implements TriggerAction.AfterUpdate {

    public void afterUpdate(List<SObject> newList, List<SObject> oldList) {
        Map<Id, Lead> oldMap = new Map<Id, Lead>((List<Lead>) oldList);

        Map<Id, Lead> convertedLeads = new Map<Id, Lead>();
        for (Lead l : (List<Lead>) newList) {
            if (l.IsConverted && !oldMap.get(l.Id).IsConverted && l.ConvertedAccountId != null) {
                convertedLeads.put(l.Id, l);
            }
        }
        if (convertedLeads.isEmpty()) {
            return;
        }
        Map<Id, Id> branchByLead = resolveBranchAccounts(convertedLeads.values());

        // 1) Competitor Information rows already on the Lead: link the same row to the converted Account/Opportunity
        List<Opportunity_Competitor__c> toUpdate = [
            SELECT Id, Lead__c, Competitor__c
            FROM Opportunity_Competitor__c
            WHERE Lead__c IN :convertedLeads.keySet()
        ];
        Set<String> leadCompetitorKeys = new Set<String>();
        for (Opportunity_Competitor__c oc : toUpdate) {
            Lead l = convertedLeads.get(oc.Lead__c);
            oc.Account__c = branchByLead.get(l.Id);
            if (l.ConvertedOpportunityId != null) {
                oc.Opportunity__c = l.ConvertedOpportunityId;
            }
            leadCompetitorKeys.add(oc.Lead__c + '-' + oc.Competitor__c);
        }

        // Rows the converted Opportunity already got (e.g. copied from an existing Account's competitors)
        Set<Id> oppIds = new Set<Id>();
        for (Lead l : convertedLeads.values()) {
            if (l.ConvertedOpportunityId != null) {
                oppIds.add(l.ConvertedOpportunityId);
            }
        }
        Set<String> oppCompetitorKeys = new Set<String>();
        for (Opportunity_Competitor__c oc : [
            SELECT Opportunity__c, Competitor__c FROM Opportunity_Competitor__c WHERE Opportunity__c IN :oppIds
        ]) {
            oppCompetitorKeys.add(oc.Opportunity__c + '-' + oc.Competitor__c);
        }

        // 2) Competitors linked the old way (Competitor__c.Associated_Lead__c): create a junction row,
        //    unless the Lead or the converted Opportunity already has one for that competitor
        List<Opportunity_Competitor__c> toInsert = new List<Opportunity_Competitor__c>();
        for (Competitor__c comp : [
            SELECT Id, Associated_Lead__c
            FROM Competitor__c
            WHERE Associated_Lead__c IN :convertedLeads.keySet()
        ]) {
            Lead l = convertedLeads.get(comp.Associated_Lead__c);
            if (leadCompetitorKeys.add(l.Id + '-' + comp.Id)
                    && !oppCompetitorKeys.contains(l.ConvertedOpportunityId + '-' + comp.Id)) {
                toInsert.add(new Opportunity_Competitor__c(
                    Lead__c = l.Id,
                    Account__c = branchByLead.get(l.Id),
                    Opportunity__c = l.ConvertedOpportunityId,
                    Competitor__c = comp.Id
                ));
            }
        }

        // Partial success: a bad row must not block the Lead conversion
        if (!toUpdate.isEmpty()) {
            Database.update(toUpdate, false);
        }
        if (!toInsert.isEmpty()) {
            Database.insert(toInsert, false);
        }
    }

    // Competitors belong on the Branch account, not the Parent Entity. Lead convert creates/uses the Entity;
    // Account_Entity_Create_Branch_Account adds a Branch under it and the Opportunity lands on that Branch.
    // Order: converted Opportunity's Branch > converted Account if it is a Branch > newest Branch under it > converted Account.
    private static Map<Id, Id> resolveBranchAccounts(List<Lead> leads) {
        Set<Id> accIds = new Set<Id>();
        Set<Id> oppIds = new Set<Id>();
        for (Lead l : leads) {
            accIds.add(l.ConvertedAccountId);
            if (l.ConvertedOpportunityId != null) oppIds.add(l.ConvertedOpportunityId);
        }
        Map<Id, Id> oppBranch = new Map<Id, Id>();
        for (Opportunity o : [SELECT Id, AccountId FROM Opportunity
                              WHERE Id IN :oppIds AND Account.RecordType.DeveloperName = 'Branch']) {
            oppBranch.put(o.Id, o.AccountId);
        }
        Set<Id> branchIds = new Set<Id>();
        Map<Id, Id> newestBranchUnder = new Map<Id, Id>();
        for (Account a : [SELECT Id, ParentId FROM Account
                          WHERE (Id IN :accIds OR ParentId IN :accIds) AND RecordType.DeveloperName = 'Branch'
                          ORDER BY CreatedDate DESC]) {
            branchIds.add(a.Id);
            if (a.ParentId != null && !newestBranchUnder.containsKey(a.ParentId)) newestBranchUnder.put(a.ParentId, a.Id);
        }
        Map<Id, Id> result = new Map<Id, Id>();
        for (Lead l : leads) {
            Id target = oppBranch.get(l.ConvertedOpportunityId);
            if (target == null && branchIds.contains(l.ConvertedAccountId)) target = l.ConvertedAccountId;
            if (target == null) target = newestBranchUnder.get(l.ConvertedAccountId);
            result.put(l.Id, target != null ? target : l.ConvertedAccountId);
        }
        return result;
    }
}