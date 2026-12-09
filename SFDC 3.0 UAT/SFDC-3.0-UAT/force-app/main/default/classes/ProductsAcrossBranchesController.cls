public with sharing class ProductsAcrossBranchesController {

    public class ProductRow {
        @AuraEnabled public String name;
        @AuraEnabled public String materialNumber;
    }

    public class BranchProducts {
        @AuraEnabled public String branchId;
        @AuraEnabled public String branchName;
        @AuraEnabled public List<ProductRow> products;
    }

    @AuraEnabled(cacheable=true)
    public static List<BranchProducts> getProductsByBranch(Id accountId) {
        List<BranchProducts> result = new List<BranchProducts>();
        if (accountId == null) return result;

        Account current = [SELECT Id, ParentId FROM Account WHERE Id = :accountId LIMIT 1];
        if (current.ParentId == null) return result;

        Map<Id, BranchProducts> byBranch = new Map<Id, BranchProducts>();
        for (Account sibling : [
            SELECT Id, Name
            FROM Account
            WHERE ParentId = :current.ParentId AND Id != :accountId
            ORDER BY Name
        ]) {
            BranchProducts bp = new BranchProducts();
            bp.branchId = sibling.Id;
            bp.branchName = sibling.Name;
            bp.products = new List<ProductRow>();
            byBranch.put(sibling.Id, bp);
        }
        if (byBranch.isEmpty()) return result;

        Map<Id, Set<String>> seenByBranch = new Map<Id, Set<String>>();
        for (Id bid : byBranch.keySet()) seenByBranch.put(bid, new Set<String>());

        for (OpportunityLineItem oli : [
            SELECT Opportunity.AccountId,
                   PricebookEntry.Product2.Name,
                   PricebookEntry.Product2.ProductCode
            FROM OpportunityLineItem
            WHERE Opportunity.AccountId IN :byBranch.keySet()
              AND Opportunity.StageName = 'Closed Won'
              AND PricebookEntry.Product2.Name != NULL
            ORDER BY PricebookEntry.Product2.Name
        ]) {
            Id bid = oli.Opportunity.AccountId;
            String prodName = oli.PricebookEntry.Product2.Name;
            String matNum = oli.PricebookEntry.Product2.ProductCode;
            String dedupeKey = (matNum != null && matNum != '') ? matNum : prodName;
            if (!seenByBranch.get(bid).contains(dedupeKey)) {
                seenByBranch.get(bid).add(dedupeKey);
                ProductRow pr = new ProductRow();
                pr.name = prodName;
                pr.materialNumber = matNum;
                byBranch.get(bid).products.add(pr);
            }
        }

        for (BranchProducts bp : byBranch.values()) {
            if (!bp.products.isEmpty()) result.add(bp);
        }
        return result;
    }
}