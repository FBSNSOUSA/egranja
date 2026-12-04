-- Reverte 000200: remove as colunas e tabelas de sync e volta ao trigger padrao.
DROP TABLE IF EXISTS sync_conflicts;
DROP TABLE IF EXISTS sync_ops;

DO $$
DECLARE
    t TEXT;
BEGIN
    FOREACH t IN ARRAY ARRAY[
        'granjas', 'galpaos', 'lotes', 'pesagens', 'mortalidades',
        'feed_receipts', 'feed_consumptions', 'water_consumptions',
        'registros_ambientais', 'checklists'
    ] LOOP
        EXECUTE format('DROP TRIGGER IF EXISTS %I ON %I', 'tr_' || t || '_sync_touch', t);
        EXECUTE format('DROP INDEX IF EXISTS %I', 'idx_' || t || '_sync');
        EXECUTE format('ALTER TABLE %I DROP COLUMN IF EXISTS deleted_at', t);
        EXECUTE format('ALTER TABLE %I DROP COLUMN IF EXISTS op_id', t);
        IF t <> 'registros_ambientais' THEN
            EXECUTE format(
                'CREATE TRIGGER %I BEFORE UPDATE ON %I FOR EACH ROW EXECUTE FUNCTION update_updated_at_column()',
                'tr_' || t || '_updated_at', t);
        END IF;
    END LOOP;
END $$;

ALTER TABLE registros_ambientais DROP COLUMN IF EXISTS updated_at;
DROP FUNCTION IF EXISTS sync_touch();
