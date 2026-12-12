-- IDs de SERVIDOR da faixa importada: 7691-7999 (cliente = server - 23)
-- 1) Quantos itens de players/depot/inbox/store/market usam a faixa, por ID
SELECT 'player_items' t, itemtype, COUNT(*) qtd FROM player_items WHERE itemtype BETWEEN 7691 AND 7999 GROUP BY itemtype
UNION ALL SELECT 'player_depotitems', itemtype, COUNT(*) FROM player_depotitems WHERE itemtype BETWEEN 7691 AND 7999 GROUP BY itemtype
UNION ALL SELECT 'player_depotlockeritems', itemtype, COUNT(*) FROM player_depotlockeritems WHERE itemtype BETWEEN 7691 AND 7999 GROUP BY itemtype
UNION ALL SELECT 'player_inboxitems', itemtype, COUNT(*) FROM player_inboxitems WHERE itemtype BETWEEN 7691 AND 7999 GROUP BY itemtype
UNION ALL SELECT 'player_storeinboxitems', itemtype, COUNT(*) FROM player_storeinboxitems WHERE itemtype BETWEEN 7691 AND 7999 GROUP BY itemtype
UNION ALL SELECT 'market_offers', itemtype, COUNT(*) FROM market_offers WHERE itemtype BETWEEN 7691 AND 7999 GROUP BY itemtype
ORDER BY 1, 2;

-- 2) Moveis colocados dentro das houses ficam em tile_store (blob binario).
--    Nao da para filtrar por ID com seguranca; o jeito confiavel e listar as houses
--    que tem algo salvo e conferir no jogo (ou eu escrevo um parser do blob).
SELECT house_id, LENGTH(data) bytes FROM tile_store ORDER BY house_id;
