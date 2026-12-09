/**
 * [NEW - Configure Quote] Reads pallet / pack packing data from a product's Unit of Measure records
 * (Unit_of_Measure_Details__c) for both Configure Quote screens (India c/configureQuote and
 * US c/pgpUsQuote). Replaces the removed Product2.Pieces_Per_Pallet__c / Pallets_Per_Container__c
 * fields and the US controller's PAL-only lookup. Query-only, WITH USER_MODE; no DML.
 *
 * Rules (per UFRS-25/33/48 spec, 30-Nov-2026):
 *  - Pallet rows: Alternative_UOM__c = PAL or 5PL, or starts with PL or PJ. PLO excluded (it is a frame).
 *  - Pack row:    PAC; if none, CAR. TRY ignored.
 *  - Pieces = Numerator__c / Denominator__c (blank/0 denominator -> 1). Blank, 0 or non-whole -> null (no default).
 *  - Height = Height__c + Dimension_Unit__c; Weight = Gross_Weight__c + Unit_of_Weight__c; 0 treated as blank.
 *  - Only products whose Base_Unit_of_Measure__c = EA are returned; others have no packing (rep types).
 */
public with sharing class ProductPackingService {

    public class Pallet {
        @AuraEnabled public String code;        // Alternative_UOM__c value, e.g. PL1
        @AuraEnabled public String label;       // picklist label + " (N pcs)"
        @AuraEnabled public Decimal pieces;     // whole number or null
        @AuraEnabled public Decimal height;     // null when blank/0
        @AuraEnabled public String heightUnit;
        @AuraEnabled public Decimal weight;     // null when blank/0
        @AuraEnabled public String weightUnit;
    }

    public class Packing {
        @AuraEnabled public List<Pallet> pallets = new List<Pallet>();
        @AuraEnabled public Decimal piecesPerPack; // whole number or null
    }

    /** Returns packing per product, keyed by Product Id as String (Aura needs String map keys).
     *  Called from the India/US controllers (not directly from LWC), so not @AuraEnabled. */
    public static Map<String, Packing> getPacking(Set<Id> productIds) {
        Map<String, Packing> result = new Map<String, Packing>();
        if (productIds == null || productIds.isEmpty()) {
            return result;
        }

        // Alternative_UOM__c value -> picklist label (for the dropdown text).
        Map<String, String> uomLabels = new Map<String, String>();
        for (Schema.PicklistEntry pe : Unit_of_Measure_Details__c.Alternative_UOM__c.getDescribe().getPicklistValues()) {
            uomLabels.put(pe.getValue(), pe.getLabel());
        }

        // Pack candidates per product (PAC preferred over CAR).
        Map<Id, Decimal> packPac = new Map<Id, Decimal>();
        Map<Id, Decimal> packCar = new Map<Id, Decimal>();

        for (Unit_of_Measure_Details__c u : [
            SELECT Product__c, Alternative_UOM__c, Numerator__c, Denominator__c,
                   Height__c, Dimension_Unit__c, Gross_Weight__c, Unit_of_Weight__c
            FROM Unit_of_Measure_Details__c
            WHERE Product__c IN :productIds
              AND Product__r.Base_Unit_of_Measure__c = 'EA'
            WITH USER_MODE
            ORDER BY Alternative_UOM__c
        ]) {
            String code = u.Alternative_UOM__c;
            if (String.isBlank(code)) { continue; }
            Decimal pieces = piecesOf(u.Numerator__c, u.Denominator__c);

            if (isPallet(code)) {
                Packing p = result.get(u.Product__c);
                if (p == null) { p = new Packing(); result.put(u.Product__c, p); }
                Pallet pal = new Pallet();
                pal.code = code;
                pal.pieces = pieces;
                pal.label = (uomLabels.containsKey(code) ? uomLabels.get(code) : code)
                    + (pieces != null ? ' (' + pieces.stripTrailingZeros().format() + ' pcs)' : '');
                pal.height = blankZero(u.Height__c);
                pal.heightUnit = pal.height != null ? u.Dimension_Unit__c : null;
                pal.weight = blankZero(u.Gross_Weight__c);
                pal.weightUnit = pal.weight != null ? u.Unit_of_Weight__c : null;
                p.pallets.add(pal);
            } else if (code == 'PAC') {
                packPac.put(u.Product__c, pieces);
            } else if (code == 'CAR') {
                packCar.put(u.Product__c, pieces);
            }
            // TRY and everything else ignored.
        }

        // Attach pieces-per-pack; ensure every queried EA product with a pack-only (no pallet) still gets a Packing.
        Set<Id> withPack = new Set<Id>();
        withPack.addAll(packPac.keySet());
        withPack.addAll(packCar.keySet());
        for (Id pid : withPack) {
            Packing p = result.get(pid);
            if (p == null) { p = new Packing(); result.put(pid, p); }
            p.piecesPerPack = packPac.containsKey(pid) ? packPac.get(pid) : packCar.get(pid);
        }
        return result;
    }

    private static Boolean isPallet(String code) {
        if (code == 'PLO') { return false; }
        if (code == 'PAL' || code == '5PL') { return true; }
        return code.startsWith('PL') || code.startsWith('PJ');
    }

    /** Numerator / Denominator, whole number > 0 only; otherwise null (no default). */
    private static Decimal piecesOf(Decimal num, Decimal den) {
        if (num == null) { return null; }
        Decimal d = (den == null || den == 0) ? 1 : den;
        Decimal raw = num / d;
        if (raw == null || raw <= 0) { return null; }
        return (raw == raw.longValue()) ? raw.setScale(0) : null;
    }

    private static Decimal blankZero(Decimal v) {
        return (v == null || v == 0) ? null : v;
    }
}