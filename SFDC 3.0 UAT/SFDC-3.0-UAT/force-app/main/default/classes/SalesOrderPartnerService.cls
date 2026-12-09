/**
 * @description : Sales Order (Order__c) party rules. Ship-To / Bill-To must be the Sold-To itself or a
 *                partner function of the Sold-To that is already in SAP ("SAP partner synced"):
 *                SH (Ship-to) for Ship-To, BP (Bill-to) for Bill-To, on the Sold-To's Sales Area with the
 *                order's Sales Org / Distribution Channel / Division.
 *                Used by SalesOrderPartnerValidation (save check) and OpportunityToOrderHandler (defaults).
 *                Without sharing: the check must see every partner function, whatever the user can read.
 */
public without sharing class SalesOrderPartnerService {

    public static final String SHIP_TO = 'SH';
    public static final String BILL_TO = 'BP';
    private static final String SOLD_TO_SA = 'SP';

    /**
    * @description : Synced partners per Sold-To Sales Area and partner function.
    *                Key = salesAreaKey(soldTo, org, channel, division) + '|' + function, value = Business Partner Ids.
    */
    public static Map<String, Set<Id>> syncedPartners(Set<Id> soldToIds) {
        Map<String, Set<Id>> result = new Map<String, Set<Id>>();
        soldToIds.remove(null);
        if (soldToIds.isEmpty()) {
            return result;
        }
        for (Partner_Function__c pf : [
            SELECT Business_Partner__c, Partner_Function__c, Sales_Area__r.Account__c, Sales_Area__r.Sales_Org__c,
                Sales_Area__r.Distribution_Channel__c, Sales_Area__r.Division__c
            FROM Partner_Function__c
            WHERE Sales_Area__r.Account__c IN :soldToIds
            AND Partner_Function__c IN (:SHIP_TO, :BILL_TO)
            AND SAP_Partner_Synced__c = true
            AND Business_Partner__c != null WITH SYSTEM_MODE
        ]) {
            String key = salesAreaKey(pf.Sales_Area__r.Account__c, pf.Sales_Area__r.Sales_Org__c,
                pf.Sales_Area__r.Distribution_Channel__c, pf.Sales_Area__r.Division__c) + '|' + pf.Partner_Function__c;
            if (!result.containsKey(key)) {
                result.put(key, new Set<Id>());
            }
            result.get(key).add(pf.Business_Partner__c);
        }
        return result;
    }

    public static String salesAreaKey(Id soldToId, String salesOrg, String channel, String division) {
        return soldToId + '|' + salesOrg + '|' + channel + '|' + division;
    }

    /**
    * @description : True when partyId may be used for the given function on an order of this Sold-To / Sales Area.
    */
    public static Boolean isAllowed(Id partyId, Id soldToId, String salesAreaKey, String function, Map<String, Set<Id>> synced) {
        if (partyId == null || partyId == soldToId) {
            return true;
        }
        Set<Id> partners = synced.get(salesAreaKey + '|' + function);
        return partners != null && partners.contains(partyId);
    }

    /**
    * @description : Default for a new order: the requested party when allowed; otherwise the only synced partner
    *                of that function; otherwise (none or several) the Sold-To itself.
    */
    public static Id defaultParty(Id requestedId, Id soldToId, String salesAreaKey, String function, Map<String, Set<Id>> synced) {
        if (soldToId == null) {
            return null;
        }
        if (requestedId != null && isAllowed(requestedId, soldToId, salesAreaKey, function, synced)) {
            return requestedId;
        }
        Set<Id> partners = synced.get(salesAreaKey + '|' + function);
        if (partners != null && partners.size() == 1) {
            return new List<Id>(partners)[0];
        }
        return soldToId;
    }

    // Partner Function Grouping each party may have; mirrors the Order__c lookup filters
    // (BP01 Sold To/Bill To/Ship To, BP05 Only Ship To, BP06 Only Bill To).
    private static final Set<String> SOLD_TO_GROUPINGS = new Set<String>{ 'BP01' };
    private static final Set<String> SHIP_TO_GROUPINGS = new Set<String>{ 'BP01', 'BP05' };
    private static final Set<String> BILL_TO_GROUPINGS = new Set<String>{ 'BP01', 'BP06' };

    /**
    * @description : Before insert of orders created from an Opportunity (Closed Won, OpportunityToOrderHandler).
    *                The Opportunity may still hold Prospect parties, which the Order lookup filters reject; that
    *                handler inserts with allOrNone=false, so the order would silently not be created. Instead:
    *                - Sold-To not an approved, SAP-synced Branch -> left blank (selected on the Sales Order later);
    *                - Bill-To blank -> taken from the Opportunity;
    *                - Ship-To / Bill-To not allowed -> the only synced partner of that function, else the Sold-To.
    *                Orders created by hand are not changed (they get the save errors from validate()).
    */
    public static void applyOpportunityDefaults(List<Order__c> orders) {
        if (PartnerFunctionSyncService.runningAsIntegrationUser()) {
            return;
        }
        List<Order__c> fromOpportunity = new List<Order__c>();
        Set<Id> opportunityIds = new Set<Id>();
        for (Order__c o : orders) {
            if (o.Opportunity__c != null) {
                fromOpportunity.add(o);
                opportunityIds.add(o.Opportunity__c);
            }
        }
        if (fromOpportunity.isEmpty()) {
            return;
        }
        Map<Id, Opportunity> opps = new Map<Id, Opportunity>([
            SELECT Id, Bill_to_Party__c, Sales_Area__c, Sales_Area__r.Account__c
            FROM Opportunity WHERE Id IN :opportunityIds WITH SYSTEM_MODE
        ]);

        Set<Id> oppSalesAreaIds = new Set<Id>();
        for (Opportunity opp : opps.values()) {
            if (opp.Sales_Area__c != null) {
                oppSalesAreaIds.add(opp.Sales_Area__c);
            }
        }
        Map<String, Set<Id>> saPartners = oppSalesAreaPartners(oppSalesAreaIds);

        Set<Id> accountIds = new Set<Id>();
        Set<Id> soldToIds = new Set<Id>();
        for (Order__c o : fromOpportunity) {
            if (o.Bill_to_Party__c == null && opps.containsKey(o.Opportunity__c)) {
                o.Bill_to_Party__c = opps.get(o.Opportunity__c).Bill_to_Party__c;
            }
            accountIds.addAll(new List<Id>{ o.Sold_to_Party__c, o.Ship_to_Party__c, o.Bill_to_Party__c });
            soldToIds.add(o.Sold_to_Party__c);
        }
        Map<String, Set<Id>> synced = syncedPartners(soldToIds);
        for (Set<Id> partners : synced.values()) {
            accountIds.addAll(partners);
        }
        for (Set<Id> partners : saPartners.values()) {
            accountIds.addAll(partners);
        }
        for (Opportunity opp : opps.values()) {
            if (opp.Sales_Area__r != null) {
                accountIds.add(opp.Sales_Area__r.Account__c);
            }
        }
        accountIds.remove(null);
        Map<Id, Account> accounts = new Map<Id, Account>([
            SELECT Id, RecordType.DeveloperName, Accout_Status__c, AccountNumber, Partner_Function_Grouping__c, SAP_Partner_Synced__c
            FROM Account WHERE Id IN :accountIds WITH SYSTEM_MODE
        ]);
        for (Order__c o : fromOpportunity) {
            Opportunity opp = opps.get(o.Opportunity__c);
            Id saId = opp?.Sales_Area__c;
            Id saAccountId = opp?.Sales_Area__r?.Account__c;

            if (saId != null) {
                Id soldToCandidate = o.Sold_to_Party__c != null ? o.Sold_to_Party__c : saAccountId;
                Id soldToId = isValidForSalesArea(soldToCandidate, saId, saAccountId, SOLD_TO_SA, saPartners, accounts)
                    ? soldToCandidate : null;
                o.Sold_to_Party__c = soldToId;
                o.Ship_to_Party__c = defaultForSalesArea(o.Ship_to_Party__c, soldToId, saId, SHIP_TO, saPartners, accounts);
                o.Bill_to_Party__c = defaultForSalesArea(o.Bill_to_Party__c, soldToId, saId, BILL_TO, saPartners, accounts);
            } else {
                Id soldToId = isApprovedBranch(o.Sold_to_Party__c, accounts, SOLD_TO_GROUPINGS) ? o.Sold_to_Party__c : null;
                String key = salesAreaKey(soldToId, o.Sales_Org__c, o.Distribution_Channel__c, o.Division__c);
                o.Sold_to_Party__c = soldToId;
                o.Ship_to_Party__c = defaultFor(o.Ship_to_Party__c, soldToId, key, SHIP_TO, synced, accounts, SHIP_TO_GROUPINGS);
                o.Bill_to_Party__c = defaultFor(o.Bill_to_Party__c, soldToId, key, BILL_TO, synced, accounts, BILL_TO_GROUPINGS);
            }
        }
    }

    public static Map<String, Set<Id>> oppSalesAreaPartners(Set<Id> salesAreaIds) {
        Map<String, Set<Id>> result = new Map<String, Set<Id>>();
        if (salesAreaIds.isEmpty()) {
            return result;
        }
        for (Partner_Function__c pf : [
            SELECT Business_Partner__c, Partner_Function__c, Sales_Area__c
            FROM Partner_Function__c
            WHERE Sales_Area__c IN :salesAreaIds
            AND Partner_Function__c IN (:SOLD_TO_SA, :SHIP_TO, :BILL_TO)
            AND SAP_Partner_Synced__c = true
            AND Business_Partner__c != null WITH SYSTEM_MODE
        ]) {
            String k = String.valueOf(pf.Sales_Area__c) + '|' + pf.Partner_Function__c;
            if (!result.containsKey(k)) {
                result.put(k, new Set<Id>());
            }
            result.get(k).add(pf.Business_Partner__c);
        }
        return result;
    }

    private static Boolean isValidForSalesArea(Id accountId, Id salesAreaId, Id saAccountId,
            String function, Map<String, Set<Id>> saPartners, Map<Id, Account> accounts) {
        if (accountId == null || salesAreaId == null) return false;
        Account acc = accounts.get(accountId);
        if (acc == null || acc.RecordType.DeveloperName != 'Branch' || acc.Accout_Status__c != 'Active') return false;
        if (function == SOLD_TO_SA && accountId == saAccountId) return true;
        Set<Id> partners = saPartners.get(String.valueOf(salesAreaId) + '|' + function);
        return partners != null && partners.contains(accountId);
    }

    private static Id defaultForSalesArea(Id requestedId, Id soldToId, Id salesAreaId, String function,
            Map<String, Set<Id>> saPartners, Map<Id, Account> accounts) {
        if (soldToId == null) return null;
        if (requestedId != null && requestedId == soldToId) return requestedId;
        if (isValidForSalesArea(requestedId, salesAreaId, null, function, saPartners, accounts)) return requestedId;
        Set<Id> partners = saPartners.get(String.valueOf(salesAreaId) + '|' + function);
        if (partners != null && partners.size() == 1) {
            Id candidate = new List<Id>(partners)[0];
            Account acc = accounts.get(candidate);
            if (acc != null && acc.RecordType.DeveloperName == 'Branch' && acc.Accout_Status__c == 'Active') return candidate;
        }
        return soldToId;
    }

    // Party default that also passes the lookup filter (approved Branch, grouping); otherwise the Sold-To
    private static Id defaultFor(Id requestedId, Id soldToId, String key, String function, Map<String, Set<Id>> synced,
                                 Map<Id, Account> accounts, Set<String> groupings) {
        Id requested = isApprovedBranch(requestedId, accounts, groupings) ? requestedId : null;
        Id candidate = defaultParty(requested, soldToId, key, function, synced);
        if (candidate == null || candidate == soldToId) {
            return candidate;
        }
        return isApprovedBranch(candidate, accounts, groupings) ? candidate : soldToId;
    }

    // Branch, status Active, SAP code filled, allowed grouping
    private static Boolean isApprovedBranch(Id accountId, Map<Id, Account> accounts, Set<String> groupings) {
        Account acc = accountId == null ? null : accounts.get(accountId);
        return acc != null
            && acc.RecordType.DeveloperName == 'Branch'
            && acc.Accout_Status__c == 'Active'
            && String.isNotBlank(acc.AccountNumber)
            && groupings.contains(acc.Partner_Function_Grouping__c);
    }

    /**
    * @description : No address is typed on the Sales Order: Shipping Address and Ship To Name come from the Ship-To
    *                account, Billing Address from the Bill-To account (account address = Billing*). Runs on insert
    *                (when the party is filled) and when the party changes; a cleared party clears its address.
    *                Skipped for the SAP integration user, so orders SAP creates / clones keep their values.
    */
    public static void copyAddresses(List<Order__c> orders, Map<Id, Order__c> oldMap) {
        if (PartnerFunctionSyncService.runningAsIntegrationUser()) {
            return;
        }
        Set<Id> accountIds = new Set<Id>();
        for (Order__c o : orders) {
            accountIds.add(o.Ship_to_Party__c);
            accountIds.add(o.Bill_to_Party__c);
        }
        accountIds.remove(null);
        Map<Id, Account> accounts = accountIds.isEmpty() ? new Map<Id, Account>() : new Map<Id, Account>([
            SELECT Id, Name, BillingStreet, BillingCity, BillingPostalCode, BillingStateCode, BillingCountryCode
            FROM Account WHERE Id IN :accountIds WITH SYSTEM_MODE
        ]);
        for (Order__c o : orders) {
            Order__c old = oldMap == null ? null : oldMap.get(o.Id);
            if (old == null ? o.Ship_to_Party__c != null : o.Ship_to_Party__c != old.Ship_to_Party__c) {
                Account shipTo = accounts.get(o.Ship_to_Party__c);
                o.Ship_To_Name__c = shipTo?.Name;
                o.ShippingAddress__Street__s = shipTo?.BillingStreet;
                o.ShippingAddress__City__s = shipTo?.BillingCity;
                o.ShippingAddress__PostalCode__s = shipTo?.BillingPostalCode;
                o.ShippingAddress__StateCode__s = shipTo?.BillingStateCode;
                o.ShippingAddress__CountryCode__s = shipTo?.BillingCountryCode;
            }
            if (old == null ? o.Bill_to_Party__c != null : o.Bill_to_Party__c != old.Bill_to_Party__c) {
                Account billTo = accounts.get(o.Bill_to_Party__c);
                o.BillingAddress__Street__s = billTo?.BillingStreet;
                o.BillingAddress__City__s = billTo?.BillingCity;
                o.BillingAddress__PostalCode__s = billTo?.BillingPostalCode;
                o.BillingAddress__StateCode__s = billTo?.BillingStateCode;
                o.BillingAddress__CountryCode__s = billTo?.BillingCountryCode;
            }
        }
    }

    private static final List<String> SHIPPING_FIELDS = new List<String>{ 'Ship_To_Name__c', 'ShippingAddress__Street__s',
        'ShippingAddress__City__s', 'ShippingAddress__PostalCode__s', 'ShippingAddress__StateCode__s', 'ShippingAddress__CountryCode__s' };
    private static final List<String> BILLING_FIELDS = new List<String>{ 'BillingAddress__Street__s', 'BillingAddress__City__s',
        'BillingAddress__PostalCode__s', 'BillingAddress__StateCode__s', 'BillingAddress__CountryCode__s' };

    /**
    * @description : UFRS: no new address may be entered directly on the Sales Order (also blocks imports / API).
    *                Run after copyAddresses: an address that differs from what copyAddresses set (or typed while the
    *                party is blank) is rejected. The SAP integration user is exempt.
    */
    public static void blockTypedAddresses(List<Order__c> orders, Map<Id, Order__c> oldMap) {
        if (PartnerFunctionSyncService.runningAsIntegrationUser()) {
            return;
        }
        for (Order__c o : orders) {
            Order__c old = oldMap == null ? null : oldMap.get(o.Id);
            if (addressTyped(o, old, SHIPPING_FIELDS, o.Ship_to_Party__c, old?.Ship_to_Party__c)) {
                o.ShippingAddress__Street__s.addError('The shipping address comes from the Ship-To account and can\'t be typed. '
                    + 'For a new Ship-To, create the Account, get it approved and synced to SAP, then select it as Ship-To.');
            }
            if (addressTyped(o, old, BILLING_FIELDS, o.Bill_to_Party__c, old?.Bill_to_Party__c)) {
                o.BillingAddress__Street__s.addError('The billing address comes from the Bill-To account and can\'t be typed. '
                    + 'For a new Bill-To, create the Account, get it approved and synced to SAP, then select it as Bill-To.');
            }
        }
    }

    // Party unchanged (or blank on insert) but address fields hold / changed to values not set by copyAddresses
    private static Boolean addressTyped(Order__c o, Order__c old, List<String> fields, Id party, Id oldParty) {
        Boolean partyCopied = old == null ? party != null : party != oldParty;
        if (partyCopied) {
            return false;
        }
        for (String f : fields) {
            Object value = o.get(f);
            if (old == null ? value != null : value != old.get(f)) {
                return true;
            }
        }
        return false;
    }

    /**
    * @description : Save check. Runs for new orders and when a party or the Sales Area fields change.
    *                The SAP integration user is exempt (orders from SAP carry SAP's own partners).
    */
    public static void validate(List<Order__c> orders, Map<Id, Order__c> oldMap) {
        if (PartnerFunctionSyncService.runningAsIntegrationUser()) {
            return;
        }
        List<Order__c> toCheck = new List<Order__c>();
        Set<Id> soldToIds = new Set<Id>();
        for (Order__c o : orders) {
            Order__c old = oldMap == null ? null : oldMap.get(o.Id);
            Boolean changed = old == null
                || o.Sold_to_Party__c != old.Sold_to_Party__c || o.Ship_to_Party__c != old.Ship_to_Party__c
                || o.Bill_to_Party__c != old.Bill_to_Party__c || o.Sales_Org__c != old.Sales_Org__c
                || o.Distribution_Channel__c != old.Distribution_Channel__c || o.Division__c != old.Division__c;
            Boolean hasPartner = (o.Ship_to_Party__c != null && o.Ship_to_Party__c != o.Sold_to_Party__c)
                || (o.Bill_to_Party__c != null && o.Bill_to_Party__c != o.Sold_to_Party__c);
            if (changed && hasPartner) {
                toCheck.add(o);
                soldToIds.add(o.Sold_to_Party__c);
            }
        }
        if (toCheck.isEmpty()) {
            return;
        }
        Map<String, Set<Id>> synced = syncedPartners(soldToIds);
        for (Order__c o : toCheck) {
            String key = salesAreaKey(o.Sold_to_Party__c, o.Sales_Org__c, o.Distribution_Channel__c, o.Division__c);
            if (o.Sold_to_Party__c == null) {
                o.Sold_to_Party__c.addError('Select the Sold-To before a different Ship-To or Bill-To.');
                continue;
            }
            if (!isAllowed(o.Ship_to_Party__c, o.Sold_to_Party__c, key, SHIP_TO, synced)) {
                o.Ship_to_Party__c.addError('Ship-To must be the Sold-To or a Ship-to (SH) partner of the Sold-To for this '
                    + 'Sales Org / Distribution Channel / Division that has been pushed to SAP. Add the partner function '
                    + 'on the Sold-To\'s Sales Area and run Sync Partner Functions on the Entity first.');
            }
            if (!isAllowed(o.Bill_to_Party__c, o.Sold_to_Party__c, key, BILL_TO, synced)) {
                o.Bill_to_Party__c.addError('Bill-To must be the Sold-To or a Bill-to (BP) partner of the Sold-To for this '
                    + 'Sales Org / Distribution Channel / Division that has been pushed to SAP. Add the partner function '
                    + 'on the Sold-To\'s Sales Area and run Sync Partner Functions on the Entity first.');
            }
        }
    }
}