/**
 * @description : Customer master defaults for the New Opportunity form (opp-10, opp-11, opp-03, opp-24).
 *                Gives the form the values Opportunity_Before_Save would set on save, so the user sees them
 *                before saving, and again whenever the Account is changed on the form:
 *                - Sales Area: oldest active Sales Area of the Account (same pick as the flow on create);
 *                - Sales Org / Distributor Channel / Division, Payment Terms (4100 without terms -> Z035),
 *                  Inco Terms from that Sales Area; LOB and Pallet Height from the Account; Storage Terms from
 *                  the Account for Existing Product only (NPD users choose them, opp-03);
 *                - Order Type from the Sales Area channel (01 Domestic, 02 Export, Purchase Order Type
 *                  Standard Order, its controlling value); with no Sales Area,
 *                  Sri Lanka / France users get Domestic (the opp-11 rule);
 *                - Sold-To / Bill-To / Ship-To from the Sales Area's synced partner functions, only when
 *                  the Account has a Sales Area (prospects stay blank). One partner -> that one; several ->
 *                  the Account itself when it is one of them, else blank. Every default also passes the
 *                  Opportunity lookup filter, so it can never block the save.
 *                An Entity Account is swapped for its oldest Branch, as Opportunity_Entity_To_Branch_Account
 *                does on save. The Account must be visible to the user; the rest is read in system mode,
 *                like the before-save flow that sets the same values
 *                (record sharing still applies: the class is with sharing).
 */
public with sharing class OpportunityDefaultsController {
    private static final Set<String> PARTNER_STATUSES = new Set<String>{ 'Prospect', 'Active', 'Activation Pending' };
    private static final Set<String> SOLD_TO_GROUPINGS = new Set<String>{ 'BP01', 'BP06' };
    private static final Set<String> BILL_TO_GROUPINGS = new Set<String>{ 'BP01', 'BP06' };
    private static final Set<String> SHIP_TO_GROUPINGS = new Set<String>{ 'BP01', 'BP06', 'BP05' };
    private static final Set<String> DOMESTIC_USER_COUNTRIES = new Set<String>{ 'Sri Lanka', 'France', 'LK', 'FR' };

    public class Defaults {
        @AuraEnabled public Id accountId;
        @AuraEnabled public Id parentAccountId;
        @AuraEnabled public Id salesAreaId;
        @AuraEnabled public String salesOrg;
        @AuraEnabled public String channel;
        @AuraEnabled public String division;
        @AuraEnabled public String paymentTerms;
        @AuraEnabled public String incoTerms;
        @AuraEnabled public String storageTerms;
        @AuraEnabled public String lob;
        @AuraEnabled public String palletHeight;
        @AuraEnabled public String orderType;
        @AuraEnabled public String purchaseOrderType;
        @AuraEnabled public Id soldTo;
        @AuraEnabled public Id billTo;
        @AuraEnabled public Id shipTo;
    }

    @AuraEnabled
    public static Defaults getDefaults(Id accountId, Id recordTypeId) {
        Defaults d = new Defaults();
        if (accountId == null) {
            return d;
        }
        // The user must be able to see the Account; its fields are then read like the before-save flow does
        if ([SELECT Id FROM Account WHERE Id = :accountId WITH USER_MODE LIMIT 1].isEmpty()) {
            return d;
        }
        Account acc = [
            SELECT Id, ParentId, RecordType.DeveloperName, Storage_Terms_SAP__c, Line_of_Business__c, Pallet_Height__c
            FROM Account WHERE Id = :accountId WITH SYSTEM_MODE LIMIT 1
        ];
        if (acc.RecordType?.DeveloperName == 'Parent_Entity') {
            List<Account> branches = [
                SELECT Id, ParentId, RecordType.DeveloperName, Storage_Terms_SAP__c, Line_of_Business__c, Pallet_Height__c
                FROM Account
                WHERE ParentId = :acc.Id AND RecordType.DeveloperName = 'Branch'
                WITH SYSTEM_MODE ORDER BY CreatedDate ASC LIMIT 1
            ];
            if (branches.isEmpty()) {
                d.accountId = acc.Id;
                return d;
            }
            acc = branches[0];
        }
        d.accountId = acc.Id;
        d.parentAccountId = acc.ParentId;
        d.storageTerms = isNpd(recordTypeId) ? null : acc.Storage_Terms_SAP__c;
        d.lob = acc.Line_of_Business__c;
        d.palletHeight = acc.Pallet_Height__c;

        List<Sales_Area__c> areas = [
            SELECT Id, Sales_Org__c, Distribution_Channel__c, Division__c, Payment_Terms__c, Inco_Terms__c
            FROM Sales_Area__c
            WHERE Account__c = :acc.Id AND Deactive__c = false
            WITH SYSTEM_MODE ORDER BY CreatedDate ASC LIMIT 1
        ];
        if (areas.isEmpty()) {
            if (isDomesticUser()) {
                d.orderType = 'ZDOM';
                d.purchaseOrderType = 'Standard Order';
                d.channel = '01';
            }
            return d;
        }
        Sales_Area__c sa = areas[0];
        d.salesAreaId = sa.Id;
        d.salesOrg = sa.Sales_Org__c;
        d.channel = sa.Distribution_Channel__c;
        d.division = sa.Division__c;
        d.paymentTerms = String.isNotBlank(sa.Payment_Terms__c) ? sa.Payment_Terms__c : (sa.Sales_Org__c == '4100' ? 'Z035' : null);
        d.incoTerms = sa.Inco_Terms__c;
        d.orderType = sa.Distribution_Channel__c == '01' ? 'ZDOM' : (sa.Distribution_Channel__c == '02' ? 'ZEXO' : null);
        d.purchaseOrderType = d.orderType == null ? null : 'Standard Order';
        applyPartners(d, sa.Id);
        return d;
    }

    private static Boolean isNpd(Id recordTypeId) {
        Schema.RecordTypeInfo info = recordTypeId == null ? null
            : Schema.SObjectType.Opportunity.getRecordTypeInfosById().get(recordTypeId);
        return info != null && info.getDeveloperName() == 'New_Product_Development';
    }

    private static Boolean isDomesticUser() {
        User u = [SELECT Country, CountryCode FROM User WHERE Id = :UserInfo.getUserId() WITH SYSTEM_MODE];
        return DOMESTIC_USER_COUNTRIES.contains(u.Country) || DOMESTIC_USER_COUNTRIES.contains(u.CountryCode);
    }

    private static void applyPartners(Defaults d, Id salesAreaId) {
        Map<String, Set<Id>> partners = SalesOrderPartnerService.oppSalesAreaPartners(new Set<Id>{ salesAreaId });
        Set<Id> candidateIds = new Set<Id>{ d.accountId };
        for (Set<Id> ids : partners.values()) {
            candidateIds.addAll(ids);
        }
        Map<Id, Account> candidates = new Map<Id, Account>([
            SELECT Id, ParentId, RecordType.DeveloperName, Accout_Status__c, Partner_Function_Grouping__c
            FROM Account WHERE Id IN :candidateIds WITH SYSTEM_MODE
        ]);
        d.soldTo = passesFilter(d.accountId, d.parentAccountId, candidates, SOLD_TO_GROUPINGS) ? d.accountId : null;
        d.billTo = pick(d, partners.get(salesAreaId + '|' + SalesOrderPartnerService.BILL_TO), candidates, BILL_TO_GROUPINGS);
        d.shipTo = pick(d, partners.get(salesAreaId + '|' + SalesOrderPartnerService.SHIP_TO), candidates, SHIP_TO_GROUPINGS);
    }

    // One allowed partner -> it; several -> the Account itself when allowed and listed; none synced -> the Account itself
    private static Id pick(Defaults d, Set<Id> synced, Map<Id, Account> candidates, Set<String> groupings) {
        Set<Id> allowed = new Set<Id>();
        for (Id partnerId : synced == null ? new Set<Id>() : synced) {
            if (passesFilter(partnerId, d.parentAccountId, candidates, groupings)) {
                allowed.add(partnerId);
            }
        }
        if (allowed.size() == 1) {
            return new List<Id>(allowed)[0];
        }
        Boolean selfAllowed = passesFilter(d.accountId, d.parentAccountId, candidates, groupings);
        if (allowed.isEmpty()) {
            return (synced == null || synced.isEmpty()) && selfAllowed ? d.accountId : null;
        }
        return allowed.contains(d.accountId) ? d.accountId : null;
    }

    // Same conditions as the Sold/Bill/Ship-To lookup filters on Opportunity
    private static Boolean passesFilter(Id accountId, Id parentAccountId, Map<Id, Account> candidates, Set<String> groupings) {
        Account a = accountId == null ? null : candidates.get(accountId);
        return a != null
            && a.RecordType?.DeveloperName == 'Branch'
            && PARTNER_STATUSES.contains(a.Accout_Status__c)
            && groupings.contains(a.Partner_Function_Grouping__c)
            && a.ParentId == parentAccountId;
    }
}