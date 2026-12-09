/**
 * @description : Test data for the partner sync and Sales Order party tests: one Entity with
 *                - soldTo   : approved Sold-To branch (BP01, SAP code -> Active) with a Sales Area 1100/01/00
 *                - shipTo   : approved Ship-To only branch (BP05, SAP code)
 *                - soldTo2  : second approved Sold-To branch (BP01, SAP code) with the same Sales Area values
 *                - prospect : Sold-To branch still a Prospect (no SAP code)
 */
@IsTest
public class PartnerSyncTestData {

    public static final String SALES_ORG = '1100';
    public static final String CHANNEL = '01';
    public static final String DIVISION = '00';

    public Account entity;
    public Account soldTo;
    public Account shipTo;
    public Account soldTo2;
    public Account prospect;
    public Sales_Area__c salesArea;
    public Sales_Area__c salesArea2;

    public static PartnerSyncTestData create() {
        PartnerSyncTestData d = new PartnerSyncTestData();
        String country;
        for (Schema.PicklistEntry e : Account.Country__c.getDescribe().getPicklistValues()) {
            if (e.isActive()) {
                country = e.getValue();
                break;
            }
        }
        Map<String, Schema.RecordTypeInfo> rts = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName();
        Id branchRt = rts.get('Branch').getRecordTypeId();

        d.entity = new Account(Name = 'PS Entity', Country__c = country,
            RecordTypeId = rts.get('Parent_Entity').getRecordTypeId(), Accout_Status__c = 'Prospect');
        insert d.entity;

        d.soldTo = branch('PS Sold To', country, branchRt, d.entity.Id, 'BP01', '600990001', '1 Sold Road', 'Pune');
        d.shipTo = branch('PS Ship To', country, branchRt, d.entity.Id, 'BP05', '300990001', '2 Ship Road', 'Mumbai');
        d.soldTo2 = branch('PS Sold To 2', country, branchRt, d.entity.Id, 'BP01', '600990002', '3 Other Road', 'Delhi');
        d.prospect = branch('PS Prospect', country, branchRt, d.entity.Id, 'BP01', null, '4 New Road', 'Surat');
        d.prospect.Accout_Status__c = 'Prospect';
        insert new List<Account>{ d.soldTo, d.shipTo, d.soldTo2, d.prospect };

        // Incoterm_Location__c is required on Sales Area in DEV
        d.salesArea = new Sales_Area__c(Account__c = d.soldTo.Id, Sales_Org__c = SALES_ORG, Distribution_Channel__c = CHANNEL,
            Division__c = DIVISION, Incoterm_Location__c = 'Pune');
        d.salesArea2 = new Sales_Area__c(Account__c = d.soldTo2.Id, Sales_Org__c = SALES_ORG, Distribution_Channel__c = CHANNEL,
            Division__c = DIVISION, Incoterm_Location__c = 'Delhi');
        insert new List<Sales_Area__c>{ d.salesArea, d.salesArea2 };
        d.refresh();
        return d;
    }

    private static Account branch(String name, String country, Id rt, Id parentId, String grouping, String sapCode, String street, String city) {
        return new Account(Name = name, Country__c = country, RecordTypeId = rt, ParentId = parentId,
            Partner_Function_Grouping__c = grouping, AccountNumber = sapCode,
            Accout_Status__c = sapCode == null ? 'Prospect' : 'Active', BillingStreet = street, BillingCity = city);
    }

    /** Re-reads the accounts (account automation may adjust status / address on save). */
    public void refresh() {
        Map<Id, Account> byId = new Map<Id, Account>([
            SELECT Id, Name, ParentId, AccountNumber, Accout_Status__c, BillingStreet, BillingCity,
                SAP_Partner_Synced__c, Partner_Sync_Pending__c
            FROM Account WHERE Id IN :new List<Id>{ entity.Id, soldTo.Id, shipTo.Id, soldTo2.Id, prospect.Id } WITH SYSTEM_MODE
        ]);
        entity = byId.get(entity.Id);
        soldTo = byId.get(soldTo.Id);
        shipTo = byId.get(shipTo.Id);
        soldTo2 = byId.get(soldTo2.Id);
        prospect = byId.get(prospect.Id);
    }

    public static Partner_Function__c partner(Id salesAreaId, Id businessPartnerId, String function) {
        return new Partner_Function__c(Sales_Area__c = salesAreaId, Business_Partner__c = businessPartnerId, Partner_Function__c = function);
    }

    public static Partner_Function__c reload(Id partnerFunctionId) {
        return [SELECT Id, SAP_Partner_Synced__c, Business_Partner__c, Partner_Function__c FROM Partner_Function__c WHERE Id = :partnerFunctionId WITH SYSTEM_MODE];
    }
}