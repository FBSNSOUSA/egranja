ALTER TABLE mortalidades DROP CONSTRAINT IF EXISTS fk_mortalidades_causa;
ALTER TABLE mortalidades
    ADD CONSTRAINT mortalidades_causa_check
    CHECK (causa IN ('Indefinida','Ascite','Morte Subita','Problemas Locomotores','Refugo','Onfalite','Infecciosa','Outra'));
DROP TABLE IF EXISTS causas_mortalidade;
