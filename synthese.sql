/* SUIVI GITES CHIROS
 * ------------------
 * Mise en place de la vue de projection module -> synthèse.
 */

DROP VIEW IF EXISTS gn_monitoring.v_synthese_:module_code;

CREATE OR REPLACE VIEW gn_monitoring.v_synthese_:module_code AS
WITH src AS (
    SELECT t_sources.id_source
    FROM gn_synthese.t_sources
    WHERE t_sources.name_source = concat('MONITORING_', upper(':module_code'))
    LIMIT 1
),
observers AS (
    SELECT
        array_agg(r.id_role) AS ids_observers,
        string_agg(concat(r.nom_role, ' ', r.prenom_role), ', ') AS observers,
        cvo.id_base_visit
    FROM gn_monitoring.cor_visit_observer cvo
    JOIN utilisateurs.t_roles r ON r.id_role = cvo.id_role
    GROUP BY cvo.id_base_visit
)
SELECT
     -- UUID synthèse = UUID de l'observation (niveau sujetObs)
     o.uuid_observation AS unique_id_sinp,
     -- UUID regroupement (événement) = UUID visite
    v.uuid_base_visit AS unique_id_sinp_grp,
    -- Métadonneés : Source, ID origine (obs), module, JDD
    src.id_source,
    o.id_observation AS entity_source_pk_value,
    v.id_module,
    v.id_dataset,
    ---------------
    -- Infos Relevé
    ---------------
    -- Localisation (du gîte)
    s.base_site_code AS place_name,
    s.geom as the_geom_4326,
    st_centroid(s.geom) as the_geom_point,
    s.geom_local AS the_geom_local,
    5 AS "precision",
    s.altitude_min,
    s.altitude_max,
    -- Date (de la visite), toujours exacte
    v.visit_date_min as date_min,
    v.visit_date_min as date_max,
    -- Saisisseur
    v.id_digitiser,
    -- Noms observateurs : alimentent le champ observers (txt)
    obs.observers,
    -- IDs observateurs : alimentent gn_synthese.cor_observer_synthese
    obs.ids_observers,
    -- Nature d'objet géographique = 'Stationnel'
    ref_nomenclatures.get_id_nomenclature('NAT_OBJ_GEO', 'St') AS id_nomenclature_geo_object_nature,
    -- Type d'information géographique = Géoréférencement
    ref_nomenclatures.get_id_nomenclature('TYP_INF_GEO', '1') AS id_nomenclature_info_geo_type,
    -- Type de regroupement = Passage. TODO valeur par défaut t_base_visits non fonctionnelle ?
    ref_nomenclatures.get_id_nomenclature('TYP_GRP', 'PASS') as id_nomenclature_grp_typ,
    -- Source = Terrain
    ref_nomenclatures.get_id_nomenclature('STATUT_SOURCE', 'Te') AS id_nomenclature_source_status,
    -- Technique d'observation (CAMPANULE) : déduite du type de visite
    -- ATTENTION ne sera pas reprise dans la synthèse
    CASE
        -- Prospection = Prospection active dans l'habitat naturel
        WHEN ref_nomenclatures.get_cd_nomenclature((vc.data ->> 'visit_type')::integer) = 'Prospection' THEN ref_nomenclatures.get_id_nomenclature('TECHNIQUE_OBS', '131')
        -- Capture = Capture au filet japonais
        WHEN ref_nomenclatures.get_cd_nomenclature((vc.data ->> 'visit_type')::integer) = 'Capture' THEN ref_nomenclatures.get_id_nomenclature('TECHNIQUE_OBS', '11')
        -- Non renseigné
        ELSE ref_nomenclatures.get_id_nomenclature('TECHNIQUE_OBS', '133')
    end as id_nomenclature_tech_collecte_campanule,
    -- Commentaire relevé
    v.comments AS comment_context,
    --------------------
    -- Infos Observation
    --------------------
    -- Taxonomie
    o.cd_nom,
    t.lb_nom AS nom_cite,
    -- Statut d'observation (présent par défaut)
    COALESCE(
        (oc.data ->> 'id_nomenclature_observation_status')::integer,
        gn_synthese.get_default_nomenclature_value('STATUT_OBS')
    ) AS id_nomenclature_observation_status,
    -- Méthode d'observation : déduite du type de visite
    CASE
        -- Prospection / Capture = Vu
        WHEN ref_nomenclatures.get_cd_nomenclature((vc.data ->> 'visit_type')::integer) = any(array['Prospection', 'Capture']) THEN ref_nomenclatures.get_id_nomenclature('METH_OBS', '0')
        -- Non renseigné / null = Inconnu (Vu aussi ?)
        ELSE ref_nomenclatures.get_id_nomenclature('METH_OBS', '21')
    END as id_nomenclature_obs_technique,
    -- État biologique (Non renseigné par défaut)
    COALESCE(
        (oc.data ->> 'id_nomenclature_bio_condition')::integer,
        gn_synthese.get_default_nomenclature_value('ETA_BIO')
    ) AS id_nomenclature_bio_condition,
    -- Méthode de détermination : déduite du type de visite
    CASE
        -- Prospection = Examen visuel à distance
        WHEN ref_nomenclatures.get_cd_nomenclature((vc.data ->> 'visit_type')::integer) = 'Prospection' THEN ref_nomenclatures.get_id_nomenclature('METH_DETERMIN', '18')
        -- Capture = Examen biométrique
        WHEN ref_nomenclatures.get_cd_nomenclature((vc.data ->> 'visit_type')::integer) = 'Capture' THEN ref_nomenclatures.get_id_nomenclature('METH_DETERMIN', '8')
        -- Non renseigné
        ELSE ref_nomenclatures.get_id_nomenclature('METH_DETERMIN', '1')
    end as id_nomenclature_determination_method,
    -- Traduction Activité chiro -> Statut biologique
    case
        -- Statut bio renseigné
        WHEN ((oc.data ->> 'id_nomenclature_bio_status')) IS NOT NULL THEN (oc.data ->> 'id_nomenclature_bio_status')::integer
        -- Reproduction
        WHEN ref_nomenclatures.get_cd_nomenclature((oc.data ->> 'chiro_activity')::integer) = ANY (ARRAY['Accouplement', 'Swarming', 'Maternité', 'Maternité ?']) THEN ref_nomenclatures.get_id_nomenclature('STATUT_BIO', '3')
        -- Hibernation
        WHEN ref_nomenclatures.get_cd_nomenclature((oc.data ->> 'chiro_activity')::integer) = 'Hibernation' THEN ref_nomenclatures.get_id_nomenclature('STATUT_BIO', '4')
        -- Estivage
        WHEN ref_nomenclatures.get_cd_nomenclature((oc.data ->> 'chiro_activity')::integer) = 'Estivage' THEN ref_nomenclatures.get_id_nomenclature('STATUT_BIO', '5')
        -- Autres cas : Non renseigné
        ELSE ref_nomenclatures.get_id_nomenclature('STATUT_BIO', '1')
    END AS id_nomenclature_bio_status,
    -- Commentaire observation
    o.comments AS comment_description,
    ---------------------
    -- Infos Dénombrement (chiros : même objet)
    ---------------------
    -- Dénombrement min / max
    (oc.data ->> 'count')::integer AS count_min,
    (oc.data ->> 'count')::integer AS count_max,
    -- Objet dénombrement = Individus
    ref_nomenclatures.get_id_nomenclature('OBJ_DENBR', 'IND') AS id_nomenclature_obj_count,
    -- Type de dénombrement : déduite du type de visite
    case
        -- Capture = Compté
        when ref_nomenclatures.get_cd_nomenclature((vc.data ->> 'visit_type')::integer) = 'Capture' then ref_nomenclatures.get_id_nomenclature('TYP_DENBR', 'Co')
        -- Sinon (dont Prospection) = Estimé
        else ref_nomenclatures.get_id_nomenclature('TYP_DENBR', 'Es')
    end AS id_nomenclature_type_count,
    -- Sexe (Inconnu par défaut)
    COALESCE(
        (oc.data ->> 'id_nomenclature_sex')::integer,
        gn_synthese.get_default_nomenclature_value('SEXE')
    ) AS id_nomenclature_sex,
    -- Stade de vie (Inconnu par défaut)
    COALESCE(
        (oc.data ->> 'id_nomenclature_life_stage')::integer,
        gn_synthese.get_default_nomenclature_value('STADE_VIE')
    ) AS id_nomenclature_life_stage,
    -- Champs additionnels (si utiles et pas déjà reportés dans les champs standards)
    jsonb_strip_nulls(jsonb_build_object(
        -- visite
        'visit_type', ref_nomenclatures.get_nomenclature_label((vc."data" ->> 'visit_type')::integer),
        'visit_duration', vc."data" ->> 'visit_duration',
        -- obs
        'chiro_activity', ref_nomenclatures.get_nomenclature_label((oc."data" ->> 'chiro_activity')::integer),
        'chiros_spot', ref_nomenclatures.get_nomenclature_label((oc."data" ->> 'id_nomenclature_chiros_spot')::integer)
    )) as additional_data,
    -- Champs techniques / suivi
    ----------------------------
    s.id_base_site,
    v.id_base_visit,
    o.id_observation,
    GREATEST(v.meta_update_date, s.meta_update_date) AS meta_update_date
-- Source = Observation
FROM gn_monitoring.t_observations o
LEFT JOIN gn_monitoring.t_observation_complements oc USING (id_observation)
JOIN taxonomie.taxref t ON t.cd_nom = o.cd_nom
-- Jointure à la Visite
JOIN gn_monitoring.t_base_visits v using (id_base_visit)
JOIN gn_monitoring.t_visit_complements vc using (id_base_visit)
-- Jointure aux Observateurs
JOIN observers obs ON obs.id_base_visit = v.id_base_visit
-- Jointure au Site
JOIN gn_monitoring.t_base_sites s using (id_base_site)
-- Métadonnées (source, module)
JOIN gn_commons.t_modules m ON m.id_module = v.id_module
JOIN src ON true
-- Toutes les données du module
WHERE m.module_code = :'module_code';


SELECT * FROM gn_monitoring.v_synthese_:module_code
